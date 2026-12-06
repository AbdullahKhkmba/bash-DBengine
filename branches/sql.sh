#! /usr/bin/bash
export db_path
shopt -s extglob

# make sure $base is set (only used if your launcher hasn't already exported it).
# Assumes this script sits in the project root, next to features/ and sql_features/.
base=${base:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}

# load the select, update and delete features once, at startup, instead of on every query
# CHANGED: delete is new in this loop
for feature in sql_select sql_update sql_delete
do
	if [[ -f "$base/sql_features/$feature.sh" ]]
	then
		source "$base/sql_features/$feature.sh"
	else
		echo "Warning: $base/sql_features/$feature.sh not found, ${feature#sql_} is disabled."
	fi
done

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
					if [[ -z "$db_path" || ! -d "$db_path" ]]; then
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
			if declare -F execute_select_query > /dev/null
			then
				execute_select_query
			else
				echo "SELECT is not available."
			fi
		;;
		"insert")
			source $base/sql_features/parsers.sh
			insert_parser "$command"
		;;
		"update")
			# NEW: same pattern as select; the function reads the global $command
			if declare -F execute_update_query > /dev/null
			then
				execute_update_query
			else
				echo "UPDATE is not available."
			fi
		;;
		"delete")
			# NEW: same pattern as select/update; the function reads the global $command
			if declare -F execute_delete_query > /dev/null
			then
				execute_delete_query
			else
				echo "DELETE is not available."
			fi
		;;
		"")
			# ignore an empty statement like ";"
		;;
		*)
			echo "Syntax error"
		;;
	esac
done
