
#!/bin/bash

select_record() {

    # ==========================================
    # 1. Validate selected database
    # ==========================================

    if [[ -z "$db_path" || ! -d "$db_path" ]]; then
        echo "Error: No database is selected or database does not exist."
        return 1
    fi

    echo "Selected database: $db_path"

    # ==========================================
    # 2. Get and validate table name
    # ==========================================

    read -rp "Enter table name: " table_name

    if [[ -z "$table_name" ]]; then
        echo "Error: Table name cannot be empty."
        return 1
    fi

    local data_file="$db_path/$table_name"
    local metadata_file="$db_path/${table_name}_metadata"

    if [[ ! -f "$data_file" || ! -f "$metadata_file" ]]; then
        echo "Error: Table does not exist."
        return 1
    fi

    # ==========================================
    # 3. Read table metadata
    # ==========================================

    local -a col_names=()
    local -a col_constraints=()
    local -a col_types=()
    local -a col_nullability=()

    local col_name constraint data_type nullability

    while IFS=: read -r col_name constraint data_type nullability _; do

        [[ -z "$col_name" ]] && continue

        col_names+=("$col_name")
        col_constraints+=("$constraint")
        col_types+=("$data_type")
        col_nullability+=("$nullability")

    done < "$metadata_file"

    if [[ ${#col_names[@]} -eq 0 ]]; then
        echo "Error: No columns found in table metadata."
        return 1
    fi

    # ==========================================
    # 4. Identify Primary Key
    # ==========================================

    local primary_key=""
    local pk_index=-1

    for i in "${!col_names[@]}"; do

        if [[ "${col_constraints[$i]}" == "PRIMARY_KEY" ]]; then
            primary_key="${col_names[$i]}"
            pk_index=$i
            break
        fi

    done

    # ==========================================
    # 5. SELECT MENU LOOP
    # ==========================================

    local choice
    local record
    local i
    local j

    while true; do

        echo
        echo "=========================================="
        echo "             SELECT MENU"
        echo "=========================================="
        echo "1. Select entire table"
        echo "2. Select specific columns"
        echo "3. Select specific rows ordered by primary key"
        echo "4. Get count of table"
        echo "5. Select DISTINCT values of a column"
        echo "0. Exit"
        echo "=========================================="

        read -rp "Choose an option: " choice

        case $choice in

            # ==========================================
            # OPTION 1: SELECT ENTIRE TABLE
            # ==========================================

            1)

                echo
                echo "========== TABLE: $table_name =========="

                for col_name in "${col_names[@]}"; do
                    printf "%-20s" "$col_name"
                done

                echo
                echo "------------------------------------------------------------"

                while IFS= read -r record || [[ -n "$record" ]]; do

                    [[ -z "$record" ]] && continue

                    local -a fields=()

                    IFS=: read -r -a fields <<< "${record}__SELECT_END__"

                    fields[$((${#fields[@]} - 1))]="${fields[$((${#fields[@]} - 1))]%__SELECT_END__}"

                    for i in "${!col_names[@]}"; do
                        printf "%-20s" "${fields[$i]}"
                    done

                    echo

                done < "$data_file"

                ;;

            # ==========================================
            # OPTION 2: SELECT SPECIFIC COLUMNS
            # ==========================================

            2)

                local requested_columns
                local requested_column
                local column_found
                local duplicate
                local -a selected_indexes=()
                local -a selected_columns=()

                read -rp "Enter column names separated by commas: " requested_columns

                IFS=',' read -r -a requested_list <<< "$requested_columns"

                selected_indexes=()
                selected_columns=()

                for requested_column in "${requested_list[@]}"; do

                    requested_column="${requested_column#"${requested_column%%[![:space:]]*}"}"
                    requested_column="${requested_column%"${requested_column##*[![:space:]]}"}"

                    if [[ -z "$requested_column" ]]; then
                        continue
                    fi

                    column_found=false
                    duplicate=false

                    for j in "${!col_names[@]}"; do

                        if [[ "${col_names[$j]}" == "$requested_column" ]]; then
                            column_found=true

                            for i in "${selected_indexes[@]}"; do
                                if [[ "$i" -eq "$j" ]]; then
                                    duplicate=true
                                    break
                                fi
                            done

                            if [[ "$duplicate" == false ]]; then
                                selected_indexes+=("$j")
                                selected_columns+=("$requested_column")
                            fi

                            break
                        fi

                    done

                    if [[ "$column_found" == false ]]; then
                        echo "Warning: Column '$requested_column' does not exist."
                    fi

                done

                if [[ ${#selected_indexes[@]} -eq 0 ]]; then
                    echo "Error: No valid columns selected."
                    break
                fi

                echo
                echo "========== SELECTED COLUMNS =========="

                for requested_column in "${selected_columns[@]}"; do
                    printf "%-20s" "$requested_column"
                done

                echo
                echo "------------------------------------------------------------"

                while IFS= read -r record || [[ -n "$record" ]]; do

                    [[ -z "$record" ]] && continue

                    local -a fields=()

                    IFS=: read -r -a fields <<< "${record}__SELECT_END__"

                    fields[$((${#fields[@]} - 1))]="${fields[$((${#fields[@]} - 1))]%__SELECT_END__}"

                    for i in "${selected_indexes[@]}"; do
                        printf "%-20s" "${fields[$i]}"
                    done

                    echo

                done < "$data_file"

                ;;

            # ==========================================
            # OPTION 3: SELECT ROWS ORDERED BY PRIMARY KEY
            # ==========================================

            3)

                if [[ "$pk_index" -eq -1 ]]; then
                    echo "Error: This table does not have a primary key."
                    break
                fi

                local number_of_rows
                local sort_field
                local temp_file

                read -rp "Enter number of rows to display: " number_of_rows

                if [[ ! "$number_of_rows" =~ ^[1-9][0-9]*$ ]]; then
                    echo "Error: Please enter a valid positive number."
                    break
                fi

                sort_field=$((pk_index + 1))

                temp_file=$(mktemp) || {
                    echo "Error: Could not create temporary file."
                    break
                }

                # Sort based on the primary key datatype.

                if [[ "${col_types[$pk_index]}" == "INT" ]]; then

                    sort -t ':' -k"${sort_field},${sort_field}"n "$data_file" > "$temp_file"

                else

                    sort -t ':' -k"${sort_field},${sort_field}" "$data_file" > "$temp_file"

                fi

                echo
                echo "========== FIRST $number_of_rows ROWS ORDERED BY $primary_key =========="

                for col_name in "${col_names[@]}"; do
                    printf "%-20s" "$col_name"
                done

                echo
                echo "------------------------------------------------------------"

                local displayed_rows=0

                while IFS= read -r record || [[ -n "$record" ]]; do

                    [[ -z "$record" ]] && continue

                    if [[ "$displayed_rows" -ge "$number_of_rows" ]]; then
                        break
                    fi

                    local -a fields=()

                    IFS=: read -r -a fields <<< "${record}__SELECT_END__"

                    fields[$((${#fields[@]} - 1))]="${fields[$((${#fields[@]} - 1))]%__SELECT_END__}"

                    for i in "${!col_names[@]}"; do
                        printf "%-20s" "${fields[$i]}"
                    done

                    echo

                    ((displayed_rows++))

                done < "$temp_file"

                rm -f "$temp_file"

                ;;

            # ==========================================
            # OPTION 4: GET TABLE COUNT
            # ==========================================

            4)

                local table_count

                table_count=$(grep -cve '^[[:space:]]*$' "$data_file")

                echo
                echo "=========================================="
                echo "Table Name: $table_name"
                echo "Total Records: $table_count"
                echo "=========================================="

                ;;

            # ==========================================
            # OPTION 5: SELECT DISTINCT VALUES
            # ==========================================

            5)

                local requested_column
                local column_found=false
                local selected_index=-1
                local value
                local existing_value
                local is_duplicate

                local -a distinct_values=()

                read -rp "Enter column name: " requested_column

                for i in "${!col_names[@]}"; do

                    if [[ "${col_names[$i]}" == "$requested_column" ]]; then
                        selected_index=$i
                        column_found=true
                        break
                    fi

                done

                if [[ "$column_found" == false ]]; then
                    echo "Error: Column '$requested_column' does not exist."
                    break
                fi

                while IFS= read -r record || [[ -n "$record" ]]; do

                    [[ -z "$record" ]] && continue

                    local -a fields=()

                    IFS=: read -r -a fields <<< "${record}__SELECT_END__"

                    fields[$((${#fields[@]} - 1))]="${fields[$((${#fields[@]} - 1))]%__SELECT_END__}"

                    value="${fields[$selected_index]}"
                    is_duplicate=false

                    for existing_value in "${distinct_values[@]}"; do

                        if [[ "$existing_value" == "$value" ]]; then
                            is_duplicate=true
                            break
                        fi

                    done

                    if [[ "$is_duplicate" == false ]]; then
                        distinct_values+=("$value")
                    fi

                done < "$data_file"

                echo
                echo "========== DISTINCT VALUES: $requested_column =========="

                for value in "${distinct_values[@]}"; do

                    if [[ -z "$value" ]]; then
                        echo "(EMPTY)"
                    else
                        echo "$value"
                    fi

                done

                echo "------------------------------------------------------------"
                echo "Total distinct values: ${#distinct_values[@]}"

                ;;

            # ==========================================
            # OPTION 0: EXIT SELECT MENU
            # ==========================================

            0)

                echo "Returning to the main menu..."
                break

                ;;

            # ==========================================
            # INVALID OPTION
            # ==========================================

            *)

                echo "Invalid option. Please try again."

                ;;

        esac

        # Pause after each operation before showing the menu again.

        if [[ "$choice" != "0" ]]; then
            echo
            read -rp "Press Enter to continue..."
        fi

    done

}

