#! /usr/bin/bash

read -p "Enter table to insert to: " table_name

data_file="$db_path/$table_name"
metadata_file="$db_path/${table_name}_metadata"
file_separator=":"

if [[ ! -e $metadata_file ]]
then 
	echo "No such table exist"
else
	
	while true
	do 
		row_data=""
		source $base/features/get_record.sh
		get_record $metadata_file
		
		# Insert row_data into table
		if [[ ! -z $row_data ]]
		then
			echo "$row_data" >> "$data_file"
		fi
		
		read -p "Want to enter a new row (yes/no)?: " choice
		choice=${choice,,}
		case $choice in
			yes|y)
				continue
				;;
			no|n)
				break
				;;
			*)
				;;
		esac
	done
fi
