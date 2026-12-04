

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
		echo "Can't have literals after brackets"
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
	
	$base/features/create_table_logic.sh $table_name "${col_names[*]}" "${col_types[*]}" "${col_constraints[*]}" "${col_nullability[*]}"
}
