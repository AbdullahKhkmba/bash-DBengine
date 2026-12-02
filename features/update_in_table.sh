#! /usr/bin/bash

find_pk_col(){
	awk -F: '
		{
			if($2 == "PRIMARY_KEY")
				print NR
		}
	' $1
}

find_value(){
	col_position=$1
	value=$2
	search_file=$3
	
	awk -F: -v p=$col_position -v v=$value '
		{
			if ($p == v)
				print NR
		}
	' $search_file
}

read -p "Enter table name: " table_name

data_file=$db_path/$table_name
metadata_file="$db_path/${table_name}_metadata"

if [[ ! -e $metadata_file ]]
then 
	echo "No such table exist"
else
	read -p "Enter PK value of desired record: " value
	
	# find no of pk column
	pk_col_position=$(find_pk_col $metadata_file)

		
	# search in that column for the pk value
	line_no=$(find_value $pk_col_position $value $data_file)
	if [[ -z $line_no ]]
	then
		echo "No such record exist"
	else
		file_separator=":"
		row_data=""
		source $base/features/get_record.sh
		get_record $metadata_file
		
		updated_data=$row_data

		sed -i "${line_no}c\\${updated_data}" "$data_file" 2> /dev/zero
		if [[ $? -eq 0 ]]
		then
			echo "Record was updated successfully"
		else
			echo "Was't able to update the record"
		fi
	fi
fi
