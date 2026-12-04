#! /usr/bin/bash
export db_path

while true 
do
	command=""
	first_line="true"
	prompt=""
	while true
	do	
		if [[ $first_line = "true" ]]
		then
	    	read -e -r -p "SQL> " line
			first_line="false"
		else
	    	read -e -r -p "> " line
		fi

	    command+="$line "

	    if [[ "$line" == *";"* ]]; then
			break
	    fi
	done
	
	command=${command,,}
	command=$(echo "$command" | cut -d ';' -f1)
	
	read -ra words <<< "$command"

	case ${words[0]} in
		"create")
			case ${words[1]} in
				"database")
					$base/features/create_database.sh ${words[2]}
				;;
				"table")
				# create table employees(emp_id int primary_key)    ;

					source $base/features/parsers.sh
					create_table_parser "$command"
				;;
				*)
					echo "Syntax error"
				;;
			esac
		;;
		"drop")
			$base/features/drop_database.sh ${words[2]}
		;;
		"use")
			# source this script because we will need this when 
			# creating the tables
			source $base/features/use_database.sh ${words[1]} "sql"
		;;
		"show")
			if [[ ${words[1]} = "databases" ]]
			then
				ls -1 $dbs_path
			else
				echo "Syntax error"
			fi
		;;
		"select")
			source $base/sql_features/sql_select.sh
			execute_select_query
		;;
		*)
			echo "Syntax error"
		;;
	esac
done
