#! /usr/bin/bash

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
	
	command=${command^^}
	command=$(echo "$command" | cut -d ';' -f1)
	
	read -ra words <<< "$command"

	case ${words[0]} in
		"CREATE")
			case ${words[1]} in
				"DATABASE")
					$base/features/create_database.sh ${words[2]}
				;;
				"TABLE")
					#TODO
				;;
				*)
					echo "Inlvalid command"
				;;
			esac
		;;
		"DROP")
			$base/features/drop_database.sh ${words[2]}
		;;
		"USE")
			# source this script because we will need this when 
			# creating the tables
			source $base/features/use_database.sh ${words[1]} "sql"
		;;
		"SHOW")
			if [[ ${words[1]} = "DATABASES" ]]
			then
				ls -1 $dbs_path
			else
				echo "Invalid command"
			fi
		;;
		*)
			echo "Invalid command"
		;;
	esac
done
