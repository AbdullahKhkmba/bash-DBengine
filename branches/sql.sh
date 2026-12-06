#! /usr/bin/bash
export db_path
shopt -s extglob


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
					source $base/sql_features/parsers.sh
					create_table_parser "$command"
				;;
				*)
					echo "Syntax error"
				;;
			esac
		;;
		"drop")
			case ${words[1]} in
				"database")
					$base/features/drop_database.sh ${words[2]}
				;;
				"table")
					source $base/features/drop_table.sh ${words[2]}
				;;
				*)
					echo "Syntax error"
				;;
			esac
			
		;;
		"use")
			# source this script because we will need this when 
			# creating the tables
			source $base/features/use_database.sh ${words[1]} "sql"
		;;
		"show")
			case ${words[1]} in
				"databases")
					ls -1 $dbs_path
				;;
				"tables")
					if [[ -z "$db_path" || ! -d "$db_path" ]]; 						then
   						 echo "No database is selected or database does not exist."
					else
						for file in "$db_path"/!(*_metadata)
						do
							basename "$file"
						done
					fi
				;;
				*)
					echo "Syntax error"
				;;
			esac
		;;
		"select")
			source $base/sql_features/sql_select.sh
			execute_select_query
		;;
		"insert")
			source $base/sql_features/parsers.sh
			insert_parser "$command"
		;;
		*)
			echo "Syntax error"
		;;
	esac
done
