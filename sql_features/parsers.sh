extract_between_brackets() {
# insert into employees values (1, abdullah, 3000);

    local between_brackets="${1}"

    local open_quote=false
    local word=""

    local -n result="${2}"

	IFS=',' read -ra result <<< "$between_brackets"	

:<<'comment'
    for (( i=0; i<${#between_brackets}; i++ ))
    do
        char="${between_brackets:i:1}"
		echo "$char"
        if [[ $char == "'" ]]
        then
            if [[ $open_quote == true ]]
            then
                open_quote=false
            else
                open_quote=true
            fi

        elif [[ $open_quote == true ]]
        then
            word+="$char"

        elif [[ $char == "," ]]
        then
            result+=("$word")
            word=""
        fi
    done
        result+=("$word")
comment

}

insert_parser(){
	command="$1"
	
	# Validate 'values' exist
    prebracket=$(echo "$command" | cut -d'(' -f1)
    
	read -ra prebracket_arr <<< "$prebracket"
	
	if [[ "${prebracket_arr[1]}" != "into" ]]
	then
		echo "Syntax error: missing 'into' keyword"
		return 1
	fi
	
	table_name="${prebracket_arr[2]}"
	if [[ -z "$db_path" || ! -d "$db_path" ]]; then
		echo "No database is selected or database does not exist."
		return 1
	fi
		
	if [[ ! -f "$table_name" ]]; then
		echo "No such table exist"
		return 1
	fi
    
    if [[ "${prebracket_arr[3]}" != "values" ]]
    then
    	echo "Syntax error: missing 'values' keyword"
    	return 1
    fi
    
    between_brackets=$(echo "$command" | cut -d'(' -f2 | cut -d')' -f1)
	post_closed_bracket=$(echo "$command" | cut -d')' -f2 | cut -d';' -f1)

	post_closed_bracket=$(echo "$post_closed_bracket" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
	
	if [[ ! -z "$post_closed_bracket" ]]
	then 
		echo "Syntax error: literals after closed bracket"
		return 1
	fi
	
	declare -a values=()
	extract_between_brackets "$between_brackets" values
	
	source $base/sql_features/insert_into_table.sh
	validate_and_insert_record $table_name "${values[*]}"
}

create_table_parser(){
	# check table name provided
	prebracket=$(echo "$command" | cut -d'(' -f1)
	read -ra prebracket_arr <<< "$prebracket"
	
	table_name="${prebracket_arr[2]}"
	if [[ -z "$table_name" ]]
	then
		echo "Table must have a name"
		return 1
	fi

	between_brackets=$(echo "$command" | cut -d'(' -f2 | cut -d')' -f1)
	post_closed_bracket=$(echo "$command" | cut -d')' -f2 | cut -d';' -f1)

	post_closed_bracket=$(echo "$post_closed_bracket" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
	
	if [[ ! -z "$post_closed_bracket" ]]
	then 
		echo "Syntax error"
		return 1
	fi

	IFS=',' read -ra columns <<< "$between_brackets"
	declare -a col_names=()
	declare -a col_types=()
	declare -a col_constraints=()
	declare -a col_nullability=()
	cols_no="${#columns[@]}"
	
	i=0
	for ((; i<$cols_no; i++))
	do
		read -ra column_info <<< "${columns[$i]}"
		
		col_info_no="${#column_info[@]}"
		if [[ $col_info_no -lt 2 ]]
		then
			echo "Column name and datatype must be at least provided"
			return 1
		fi
		
		j=0
		for ((; j<$col_info_no; j++))
		do 
			# column name
			if [[ $j -eq 0 ]]
			then
				for existing_col in "${col_names[@]}"; do
					if [[ "$existing_col" == "${column_info[$j]}" ]]; then
						duplicate=true
						return 1
					fi
				done
				col_names+=("${column_info[$j]}")
				
			# column datatype
			elif [[ $j -eq 1 ]]
			then
				col_types+=("${column_info[$j]}")
				
			# column constraint
			else
				if [[ "${column_info[$j]}" = "not_null" ]]
				then
					col_nullability+=("${column_info[$j]}")
				elif [[ "${column_info[$j]}" = "primary_key" ]]
				then
					col_constraints+=("${column_info[$j]}")
				else
					echo "Unknown constraint"
					return 1
				fi
			fi
		done
		
		if (( "${#col_constraints[@]}" < $i+1 ))
		then 
			col_constraints+=("-")
		fi
		
		if (( "${#col_nullability[@]}" < $i+1 ))
		then 
			col_nullability+=("null")
		fi
	done
	
	$base/sql_features/create_table.sh $table_name "${col_names[*]}" "${col_types[*]}" "${col_constraints[*]}" "${col_nullability[*]}"
}



