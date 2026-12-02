#!/bin/bash

while true; do

    clear

    echo "================================="
    echo "       Bash DBMS Project"
    echo "================================="
    echo "1. Prompting and Selection"
    echo "2. Writing SQL"
    echo "0. Exit"
    echo "================================="

    read -rp "Choose an option: " choice

    case $choice in

        1)
            bash ./branches/prompting.sh
            ;;

        2)
            bash ./branches/sql.sh # to be created
            ;;

        0)
            echo "Exiting the program..."
            exit 0
            ;;

        *)
            echo "Invalid option."
            sleep 1
            ;;
    esac

done
