#!/usr/bin/bash



DELIM=":"

_trim() {
	local s="$1"
	s="${s#"${s%%[![:space:]]*}"}"
	s="${s%"${s##*[![:space:]]}"}"
	printf '%s' "$s"
}

_select_error() {
	echo "Syntax error: $1"
	return 1
}

execute_select_query() {
	local US=$'\037'

	# ---------- 0. database must be selected ----------
	if [[ -z "$db_path" || ! -d "$db_path" ]]; then
		echo "No database is selected or database does not exist."
		return 1
	fi

	# ---------- 1. split the statement into its clauses ----------
	local cmd
	cmd=$(_trim "$(tr -s '[:space:]' ' ' <<< "$command")")
	cmd+=" "    # trailing space so every " keyword " pattern matches

	[[ $cmd == "select "* ]] || { _select_error "statement must start with SELECT"; return 1; }
	local rest=${cmd#select }

	[[ $rest == *" from "* ]] || { _select_error "missing column list or FROM clause"; return 1; }
	local cols_part after
	cols_part=$(_trim "${rest%% from *}")
	after=${rest#* from }

	local order_part="" has_order="false"
	if [[ $after == *" order by "* ]]; then
		has_order="true"
		order_part=$(_trim "${after#* order by }")
		after=${after%% order by *}
	fi

	local where_part="" has_where="false" table
	if [[ $after == *" where "* ]]; then
		has_where="true"
		where_part=$(_trim "${after#* where }")
		table=$(_trim "${after%% where *}")
	else
		table=$(_trim "$after")
	fi

	[[ -n "$cols_part" ]] || { _select_error "no columns specified"; return 1; }
	[[ $table =~ ^[a-z_][a-z0-9_]*$ ]] || { _select_error "invalid or missing table name '$table'"; return 1; }
	[[ $has_where == "true" && -z "$where_part" ]] && { _select_error "WHERE has no condition"; return 1; }
	[[ $has_order == "true" && -z "$order_part" ]] && { _select_error "ORDER BY has no column"; return 1; }

	# ---------- 2. check table + load metadata ----------
	local data_file="$db_path/$table"
	local meta_file="$db_path/${table}_metadata"

	[[ -f "$data_file" && -f "$meta_file" ]] || { echo "Table '$table' does not exist."; return 1; }

	local -a col_names=()
	local -A col_idx=() col_num=()
	local name dtype
	while IFS=: read -r name _ dtype _; do
		[[ -z "$name" ]] && continue
		name=${name,,}
		col_names+=("$name")
		col_idx[$name]=${#col_names[@]}
		if [[ ${dtype,,} == @(int*|float*|double*|decimal*|number*) ]]; then
			col_num[$name]="n"
		else
			col_num[$name]="s"
		fi
	done < "$meta_file"

	# ---------- 3. SELECT list ----------
	local -a sel_names=() sel_idx=()
	if [[ $cols_part == "*" ]]; then
		sel_names=("${col_names[@]}")
	else
		local c
		IFS=',' read -ra parts <<< "$cols_part"
		for c in "${parts[@]}"; do
			c=$(_trim "$c")
			[[ -z "$c" ]] && { _select_error "empty column name in SELECT list"; return 1; }
			[[ $c == "*" ]] && { _select_error "'*' cannot be combined with other columns"; return 1; }
			[[ $c =~ ^[a-z_][a-z0-9_]*$ ]] || { _select_error "invalid column name '$c'"; return 1; }
			[[ -n "${col_idx[$c]}" ]] || { echo "Column '$c' does not exist in table '$table'."; return 1; }
			sel_names+=("$c")
		done
	fi
	for c in "${sel_names[@]}"; do sel_idx+=("${col_idx[$c]}"); done

	# ---------- 4. WHERE clause ----------
	local cond_spec=""
	if [[ $has_where == "true" ]]; then
		local norm
		norm=$(sed -E 's/(<>|!=|>=|<=|=|<|>)/ \1 /g' <<< "$where_part")
		read -ra raw <<< "$norm"

		# re-join quoted strings that contained spaces
		local -a tk=()
		local cur="" in_q="" t q
		for t in "${raw[@]}"; do
			if [[ -n "$in_q" ]]; then
				cur+=" $t"
				[[ $t == *"$in_q" ]] && { tk+=("$cur"); cur=""; in_q=""; }
			elif [[ $t == [\'\"]* && ( ${#t} -eq 1 || $t != *"${t:0:1}" ) ]]; then
				in_q=${t:0:1}; cur=$t
			else
				tk+=("$t")
			fi
		done
		[[ -n "$in_q" ]] && { _select_error "unterminated string in WHERE"; return 1; }

		local n=${#tk[@]} i=0 conn="" col op val
		while (( i < n )); do
			col=${tk[i]}; op=${tk[i+1]}; val=${tk[i+2]}
			[[ -n "$col" && -n "$op" && -n "$val" ]] || { _select_error "incomplete condition in WHERE"; return 1; }
			[[ -n "${col_idx[$col]}" ]] || { echo "Column '$col' does not exist in table '$table'."; return 1; }
			[[ $op == @(=|!=|"<>"|"<"|">"|"<="|">=") ]] || { _select_error "invalid operator '$op'"; return 1; }
			[[ $val == @(and|or) || $val == @(=|!=|"<>"|"<"|">"|"<="|">=") ]] && { _select_error "missing value after '$op'"; return 1; }

			val=${val#[\'\"]}; val=${val%[\'\"]}
			if [[ ${col_num[$col]} == "n" && ! $val =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
				echo "Type error: column '$col' is numeric but got '$val'."
				return 1
			fi

			cond_spec+="${col_idx[$col]}${US}${op}${US}${val}${US}${col_num[$col]}${US}${conn}"$'\n'
			i=$((i+3))

			if (( i < n )); then
				conn=${tk[i]}
				[[ $conn == "and" || $conn == "or" ]] || { _select_error "expected AND/OR, found '$conn'"; return 1; }
				i=$((i+1))
				(( i < n )) || { _select_error "dangling '$conn' at end of WHERE"; return 1; }
			fi
		done
		cond_spec=${cond_spec%$'\n'}
	fi

	# ---------- 5. ORDER BY clause ----------
	local -a sort_args=()
	if [[ $has_order == "true" ]]; then
		local p w flags
		IFS=',' read -ra oparts <<< "$order_part"
		for p in "${oparts[@]}"; do
			read -ra w <<< "$p"
			(( ${#w[@]} >= 1 && ${#w[@]} <= 2 )) || { _select_error "invalid ORDER BY item '$(_trim "$p")'"; return 1; }
			[[ -n "${col_idx[${w[0]}]}" ]] || { echo "Column '${w[0]}' does not exist in table '$table'."; return 1; }
			flags=""
			[[ ${col_num[${w[0]}]} == "n" ]] && flags+="n" || flags+="f"
			case "${w[1]}" in
				""|asc) ;;
				desc) flags+="r" ;;
				*) _select_error "expected ASC or DESC, found '${w[1]}'"; return 1 ;;
			esac
			sort_args+=("-k${col_idx[${w[0]}]},${col_idx[${w[0]}]}${flags}")
		done
	fi

	# ---------- 6. execute: filter -> sort -> project ----------
	local header
	header=$(printf '%s | ' "${sel_names[@]}")
	header=${header% | }

	export COND_SPEC="$cond_spec"

	awk -F"$DELIM" '
	BEGIN {
		n = split(ENVIRON["COND_SPEC"], c, "\n")
		for (i = 1; i <= n; i++) {
			split(c[i], f, "\037")
			idx[i] = f[1]; op[i] = f[2]; val[i] = f[3]; num[i] = f[4]; conn[i] = f[5]
		}
	}
	function test(i,   a, b) {
		a = $(idx[i])
		if (num[i] == "n") { a = a + 0; b = val[i] + 0 }
		else               { a = tolower(a); b = tolower(val[i]) }
		if (op[i] == "=")                    return a == b
		if (op[i] == "!=" || op[i] == "<>")  return a != b
		if (op[i] == "<")                    return a <  b
		if (op[i] == ">")                    return a >  b
		if (op[i] == "<=")                   return a <= b
		if (op[i] == ">=")                   return a >= b
		return 0
	}
	NF == 0 { next }
	{
		if (n == 0) { print; next }
		total = 0; cur = test(1)
		for (i = 2; i <= n; i++) {
			t = test(i)
			if (conn[i] == "and") cur = (cur && t)
			else { total = (total || cur); cur = t }
		}
		if (total || cur) print
	}' "$data_file" \
	| { if (( ${#sort_args[@]} )); then sort -t"$DELIM" "${sort_args[@]}"; else cat; fi; } \
	| awk -F"$DELIM" -v cols="${sel_idx[*]}" -v hdr="$header" '
	BEGIN { n = split(cols, c, " "); print hdr; print "----" }
	{
		out = ""
		for (i = 1; i <= n; i++) out = out (i > 1 ? " | " : "") $(c[i])
		print out
	}
	END { printf "(%d row%s)\n", NR, (NR == 1 ? "" : "s") }'

	unset COND_SPEC
}
