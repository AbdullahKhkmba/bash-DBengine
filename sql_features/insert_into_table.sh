#! /usr/bin/bash

validate_and_insert_record(){
	table_name="$1"
	data_file="$db_path/$table_name"
	metadata_file="$db_path/${table_name}_metadata"
	file_separator=":"
	
	if [[ ! -e $metadata_file ]]
	then 
		echo "No such table exist"
		return 1
	fi
	
	read -ra values <<< "$2"

	# Validate that number of inserted values = number of columns
	array_size=${#values[@]}
	metadata_columns=$(wc -l < "$metadata_file")

	if [[ $array_size -ne $metadata_columns ]]
	then
		echo "Number of values doesn't match number of columns"
		return 1
	fi
	
	declare -i i=0
	declare -i j=1
	row_data=""
	
	# For each row insertion loop over each column
	while IFS=: read -r col_name col_PK col_datatype col_nullability _ _
	do
		# Validate nullability
		if [[ (-z "${values[$i]}" || "${values[$i]}" == 'null') && $col_nullability == 'not_null' ]] 
		then
			echo "'$col_name' column can't be NULL"
			return 1
		fi
		
		# Validate data type
		if [[ $col_datatype = 'int' && ! "${values[$i]}" =~ ^(0|[1-9][0-9]*)$ && "${values[$i]}" != "null" ]]
		then 
			echo "'$col_name' must be an integer with no leading zeros"
			return 1
		fi
		
		# Validate PK uniqeness
		if [[ $col_PK = "primary_key" ]]
		then 
			if cut -d: -f"$j" "$data_file" | grep -qxF -- "${values[$i]}"
			then
				echo "Primary key must be unique"
				return
			fi
		fi
		
		[[ $i -eq 0 ]] && row_data+="${values[$i]}" || row_data+="${file_separator}${values[$i]}"
		i+=1
		j+=1
	done < $metadata_file
	
	if [[ ! -z $row_data ]]
	then
		echo "$row_data" >> "$data_file"
		echo "1 row inserted"
	fi
}
