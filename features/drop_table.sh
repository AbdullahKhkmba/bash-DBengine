table_name=${1,,}

if [[ -z "$db_path" || ! -d "$db_path" ]]; then
	echo "No database is selected or database does not exist."
else
	if [[ -f $table_name ]]   
	then 
			rm $table_name 2> /dev/null
			rm "${table_name}_metadata" 2> /dev/null
	rtrn=$(echo $?)
			if [[ rtrn -eq 1 ]]         
			then 
				echo "Was not able to delete table"
			else
				echo "Table was deleted successfully"
			fi
	else 
		echo "No such table exist"
	fi
fi
