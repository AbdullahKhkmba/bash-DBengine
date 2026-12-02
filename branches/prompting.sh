#! /usr/bin/bash
shopt -s extglob

PS3="Main menu> "
select option in "Create database" "Use database" "Drop database" "Show databases" "exit"
do	
	case $option in
		
		"Create database")
			read -p "Enter database name: " dbname
			$base/features/create_database.sh ${dbname}
			;;
			
		"Drop database")
			read -p "Enter database name: " dbname
			$base/features/drop_database.sh ${dbname}
			;;
			
		"Use database")
			read -p "Enter database name: " dbname
			$base/features/use_database.sh ${dbname} "prompting"
			REPLY=
			;;
		"Show databases")
			ls -1 $dbs_path
			;;
		"exit")
			break
			;;
		*)
			echo "Not a valid option"
			;;
	esac
done
