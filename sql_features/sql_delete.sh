#!/usr/bin/bash
# sql_delete.sh  -  DELETE support for the bash DBMS
#
# Supported syntax:
#   delete from <table>
#          [where <col> <op> <value> [and|or <col> <op> <value> ...]];
#
# Operators in WHERE: =  !=  <>  <  >  <=  >=
# Without a WHERE clause every row of the table is deleted (table stays).
#


DELIM=":"

_del_trim() {
	local s="$1"
	s="${s#"${s%%[![:space:]]*}"}"
	s="${s%"${s##*[![:space:]]}"}"
	printf '%s' "$s"
}

_del_error() {
	echo "Syntax error: $1"
	return 1
}

execute_delete_query() {
	local US=$'\037'

	# ---------- 0. database must be selected ----------
	if [[ -z "$db_path" || ! -d "$db_path" ]]; then
		echo "No database is selected or database does not exist."
		return 1
	fi

	# ---------- 1. split the statement into clauses ----------
	local cmd
	cmd=$(_del_trim "$(tr -s '[:space:]' ' ' <<< "$command")")
	cmd+=" "

	[[ $cmd == "delete "* ]] || { _del_error "statement must start with DELETE"; return 1; }
	local rest=${cmd#delete }

	[[ $rest == "from "* ]] || { _del_error "expected FROM after DELETE"; return 1; }
	rest=" ${rest#from }"     # leading space so " where " also matches right after FROM

	local table where_part="" has_where="false"
	if [[ $rest == *" where "* ]]; then
		has_where="true"
		table=$(_del_trim "${rest%% where *}")
		where_part=$(_del_trim "${rest#* where }")
	else
		table=$(_del_trim "$rest")
	fi

	[[ $table =~ ^[a-z_][a-z0-9_]*$ ]] || { _del_error "invalid or missing table name '$table'"; return 1; }
	[[ $has_where == "true" && -z "$where_part" ]] && { _del_error "WHERE has no condition"; return 1; }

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

	# ---------- 3. WHERE clause (same grammar as SELECT / UPDATE) ----------
	local cond_spec=""
	if [[ $has_where == "true" ]]; then
		local norm
		norm=$(sed -E 's/(<>|!=|>=|<=|=|<|>)/ \1 /g' <<< "$where_part")
		read -ra raw <<< "$norm"

		local -a tk=()
		local cur="" in_q="" t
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
		[[ -n "$in_q" ]] && { _del_error "unterminated string in WHERE"; return 1; }

		local n=${#tk[@]} i=0 conn="" wcol op wval
		while (( i < n )); do
			wcol=${tk[i]}; op=${tk[i+1]}; wval=${tk[i+2]}
			[[ -n "$wcol" && -n "$op" && -n "$wval" ]] || { _del_error "incomplete condition in WHERE"; return 1; }
			[[ -n "${col_idx[$wcol]}" ]] || { echo "Column '$wcol' does not exist in table '$table'."; return 1; }
			[[ $op == @(=|!=|"<>"|"<"|">"|"<="|">=") ]] || { _del_error "invalid operator '$op'"; return 1; }
			[[ $wval == @(and|or) || $wval == @(=|!=|"<>"|"<"|">"|"<="|">=") ]] && { _del_error "missing value after '$op'"; return 1; }

			wval=${wval#[\'\"]}; wval=${wval%[\'\"]}
			if [[ ${col_num[$wcol]} == "n" && ! $wval =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
				echo "Type error: column '$wcol' is numeric but got '$wval'."
				return 1
			fi

			cond_spec+="${col_idx[$wcol]}${US}${op}${US}${wval}${US}${col_num[$wcol]}${US}${conn}"$'\n'
			i=$((i+3))

			if (( i < n )); then
				conn=${tk[i]}
				[[ $conn == "and" || $conn == "or" ]] || { _del_error "expected AND/OR, found '$conn'"; return 1; }
				i=$((i+1))
				(( i < n )) || { _del_error "dangling '$conn' at end of WHERE"; return 1; }
			fi
		done
		cond_spec=${cond_spec%$'\n'}
	fi

	# ---------- 4. execute: keep the rows that do NOT match ----------
	local tmp rc
	tmp=$(mktemp "$db_path/.delete.XXXXXX") || { echo "Cannot create a temporary file."; return 1; }

	COND_SPEC="$cond_spec" \
	awk -F"$DELIM" -v OFS="$DELIM" -v outfile="$tmp" '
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
	{
		if (NF == 0) { print > outfile; next }

		pass = 1
		if (n > 0) {
			tot = 0; cur = test(1)
			for (i = 2; i <= n; i++) {
				t = test(i)
				if (conn[i] == "and") cur = (cur && t)
				else { tot = (tot || cur); cur = t }
			}
			pass = (tot || cur)
		}

		if (pass) cnt++
		else      print > outfile
	}
	END {
		close(outfile)
		printf "(%d row%s deleted)\n", cnt, (cnt == 1 ? "" : "s")
	}' "$data_file"
	rc=$?

	if (( rc == 0 )); then
		cat "$tmp" > "$data_file"       # keeps the original file permissions
	else
		echo "Delete aborted. No rows were changed."
	fi
	rm -f "$tmp"
	return $rc
}
