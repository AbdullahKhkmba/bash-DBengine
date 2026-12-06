#!/usr/bin/bash

DELIM=":"

_upd_trim() {
	local s="$1"
	s="${s#"${s%%[![:space:]]*}"}"
	s="${s%"${s##*[![:space:]]}"}"
	printf '%s' "$s"
}

_upd_error() {
	echo "Syntax error: $1"
	return 1
}

# Split "a = 1, b = 'x, y'" on commas that are NOT inside quotes.
# Result goes into the global array UPD_ITEMS. Returns 1 on an unterminated quote.
_upd_split_assignments() {
	local s="$1" ch cur="" q="" i
	UPD_ITEMS=()
	for (( i = 0; i < ${#s}; i++ )); do
		ch=${s:i:1}
		if [[ -n "$q" ]]; then
			cur+=$ch
			[[ $ch == "$q" ]] && q=""
		elif [[ $ch == "'" || $ch == '"' ]]; then
			q=$ch
			cur+=$ch
		elif [[ $ch == "," ]]; then
			UPD_ITEMS+=("$cur")
			cur=""
		else
			cur+=$ch
		fi
	done
	[[ -n "$q" ]] && return 1
	UPD_ITEMS+=("$cur")
	return 0
}

execute_update_query() {
	local US=$'\037'

	# ---------- 0. database must be selected ----------
	if [[ -z "$db_path" || ! -d "$db_path" ]]; then
		echo "No database is selected or database does not exist."
		return 1
	fi

	# ---------- 1. split the statement into clauses ----------
	local cmd
	cmd=$(_upd_trim "$(tr -s '[:space:]' ' ' <<< "$command")")
	cmd+=" "

	[[ $cmd == "update "* ]] || { _upd_error "statement must start with UPDATE"; return 1; }
	local rest=${cmd#update }

	[[ $rest == *" set "* ]] || { _upd_error "missing table name or SET clause"; return 1; }
	local table after_set
	table=$(_upd_trim "${rest%% set *}")
	after_set=" ${rest#* set }"

	local set_part where_part="" has_where="false"
	if [[ $after_set == *" where "* ]]; then
		has_where="true"
		set_part=$(_upd_trim "${after_set%% where *}")
		where_part=$(_upd_trim "${after_set#* where }")
	else
		set_part=$(_upd_trim "$after_set")
	fi

	[[ $table =~ ^[a-z_][a-z0-9_]*$ ]] || { _upd_error "invalid or missing table name '$table'"; return 1; }
	[[ -n "$set_part" ]] || { _upd_error "SET has no assignments"; return 1; }
	[[ $has_where == "true" && -z "$where_part" ]] && { _upd_error "WHERE has no condition"; return 1; }

	# ---------- 2. check table + load metadata ----------
	local data_file="$db_path/$table"
	local meta_file="$db_path/${table}_metadata"

	[[ -f "$data_file" && -f "$meta_file" ]] || { echo "Table '$table' does not exist."; return 1; }

	local -a col_names=()
	local -A col_idx=() col_num=() col_notnull=()
	local pk_idx=0 pk_num="s"
	local name key dtype nullable
	while IFS=: read -r name key dtype nullable _; do
		[[ -z "$name" ]] && continue
		name=${name,,}
		col_names+=("$name")
		col_idx[$name]=${#col_names[@]}

		if [[ ${dtype,,} == @(int*|float*|double*|decimal*|number*) ]]; then
			col_num[$name]="n"
		else
			col_num[$name]="s"
		fi

		col_notnull[$name]="false"
		[[ ${nullable,,} == *not* ]] && col_notnull[$name]="true"

		if [[ ${key,,} == *primary* ]]; then
			pk_idx=${col_idx[$name]}
			pk_num=${col_num[$name]}
			col_notnull[$name]="true"      # a primary key can never be empty
		fi
	done < "$meta_file"

	# ---------- 3. SET clause ----------
	_upd_split_assignments "$set_part" || { _upd_error "unterminated string in SET"; return 1; }

	local set_spec="" item col val
	local -A seen=()
	local re='^([a-z_][a-z0-9_]*)[[:space:]]*=[[:space:]]*(.*)$'

	for item in "${UPD_ITEMS[@]}"; do
		item=$(_upd_trim "$item")
		[[ -z "$item" ]] && { _upd_error "empty assignment in SET list"; return 1; }
		[[ $item =~ $re ]] || { _upd_error "expected 'column = value' but found '$item'"; return 1; }
		col=${BASH_REMATCH[1]}
		val=$(_upd_trim "${BASH_REMATCH[2]}")

		[[ -n "${col_idx[$col]}" ]] || { echo "Column '$col' does not exist in table '$table'."; return 1; }
		[[ -z "${seen[$col]}" ]]    || { _upd_error "column '$col' is set more than once"; return 1; }
		seen[$col]=1

		[[ -n "$val" ]] || { _upd_error "missing value for column '$col'"; return 1; }

		# value forms: 'text'  "text"  null  bare-word/number
		if [[ ${#val} -ge 2 && $val == \'*\' ]]; then
			val=${val:1:${#val}-2}
		elif [[ ${#val} -ge 2 && $val == \"*\" ]]; then
			val=${val:1:${#val}-2}
		elif [[ $val == "null" ]]; then
			val=""
		elif [[ $val == *[[:space:]]* || $val == *[\'\"]* ]]; then
			_upd_error "text values containing spaces or quotes must be enclosed in quotes ($col)"
			return 1
		fi

		if [[ $val == *"$DELIM"* ]]; then
			echo "Value error: '$DELIM' is the field delimiter and cannot be used inside a value."
			return 1
		fi
		if [[ -z "$val" && ${col_notnull[$col]} == "true" ]]; then
			echo "Constraint error: column '$col' cannot be empty (NOT NULL / primary key)."
			return 1
		fi
		if [[ -n "$val" && ${col_num[$col]} == "n" && ! $val =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
			echo "Type error: column '$col' is numeric but got '$val'."
			return 1
		fi

		set_spec+="${col_idx[$col]}${US}${val}"$'\n'
	done
	set_spec=${set_spec%$'\n'}

	# ---------- 4. WHERE clause (same grammar as SELECT) ----------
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
		[[ -n "$in_q" ]] && { _upd_error "unterminated string in WHERE"; return 1; }

		local n=${#tk[@]} i=0 conn="" wcol op wval
		while (( i < n )); do
			wcol=${tk[i]}; op=${tk[i+1]}; wval=${tk[i+2]}
			[[ -n "$wcol" && -n "$op" && -n "$wval" ]] || { _upd_error "incomplete condition in WHERE"; return 1; }
			[[ -n "${col_idx[$wcol]}" ]] || { echo "Column '$wcol' does not exist in table '$table'."; return 1; }
			[[ $op == @(=|!=|"<>"|"<"|">"|"<="|">=") ]] || { _upd_error "invalid operator '$op'"; return 1; }
			[[ $wval == @(and|or) || $wval == @(=|!=|"<>"|"<"|">"|"<="|">=") ]] && { _upd_error "missing value after '$op'"; return 1; }

			wval=${wval#[\'\"]}; wval=${wval%[\'\"]}
			if [[ ${col_num[$wcol]} == "n" && ! $wval =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
				echo "Type error: column '$wcol' is numeric but got '$wval'."
				return 1
			fi

			cond_spec+="${col_idx[$wcol]}${US}${op}${US}${wval}${US}${col_num[$wcol]}${US}${conn}"$'\n'
			i=$((i+3))

			if (( i < n )); then
				conn=${tk[i]}
				[[ $conn == "and" || $conn == "or" ]] || { _upd_error "expected AND/OR, found '$conn'"; return 1; }
				i=$((i+1))
				(( i < n )) || { _upd_error "dangling '$conn' at end of WHERE"; return 1; }
			fi
		done
		cond_spec=${cond_spec%$'\n'}
	fi

	# ---------- 5. execute: rewrite into a temp file, then replace ----------
	local tmp rc
	tmp=$(mktemp "$db_path/.update.XXXXXX") || { echo "Cannot create a temporary file."; return 1; }

	COND_SPEC="$cond_spec" SET_SPEC="$set_spec" \
	awk -F"$DELIM" -v OFS="$DELIM" -v pk="$pk_idx" -v pknum="$pk_num" -v outfile="$tmp" '
	BEGIN {
		n = split(ENVIRON["COND_SPEC"], c, "\n")
		for (i = 1; i <= n; i++) {
			split(c[i], f, "\037")
			idx[i] = f[1]; op[i] = f[2]; val[i] = f[3]; num[i] = f[4]; conn[i] = f[5]
		}
		m = split(ENVIRON["SET_SPEC"], s, "\n")
		for (k = 1; k <= m; k++) {
			split(s[k], g, "\037")
			sidx[k] = g[1]; sval[k] = g[2]
			if (pk > 0 && sidx[k] == pk) { pkset = 1; pknew = sval[k] }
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
		hit[NR] = 0
		if (NF == 0) { out[NR] = $0; next }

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

		if (pass) {
			hit[NR] = 1; cnt++
			for (k = 1; k <= m; k++) $(sidx[k]) = sval[k]
		}
		out[NR] = $0
		if (pk > 0) rowpk[NR] = $(pk)
	}
	END {
		if (pkset) {
			if (cnt > 1) {
				print "Constraint error: the primary key would be duplicated in " cnt " rows."
				bad = 1
			} else if (cnt == 1) {
				for (r = 1; r <= NR; r++) {
					if (hit[r] || !(r in rowpk)) continue
					a = rowpk[r]; b = pknew
					if (pknum == "n") { a = a + 0; b = b + 0 }
					else              { a = tolower(a); b = tolower(b) }
					if (a == b) {
						print "Constraint error: duplicate value for the primary key."
						bad = 1
						break
					}
				}
			}
		}
		if (bad) exit 2
		for (r = 1; r <= NR; r++) print out[r] > outfile
		close(outfile)
		printf "(%d row%s updated)\n", cnt, (cnt == 1 ? "" : "s")
	}' "$data_file"
	rc=$?

	if (( rc == 0 )); then
		cat "$tmp" > "$data_file"       # keeps the original file permissions
	else
		echo "Update aborted. No rows were changed."
	fi
	rm -f "$tmp"
	return $rc
}
