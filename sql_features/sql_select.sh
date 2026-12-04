
#!/bin/bash

execute_select_query() {

    # ==========================================
    # 1. Validate selected database
    # ==========================================

    if [[ -z "$db_path" || ! -d "$db_path" ]]; then
        echo "Error: No database is selected or database does not exist."
        return 1
    fi

    # ==========================================
    # 2. Get SQL query
    # ==========================================

    local query

    read -rp "SQL> " query

    # Check mandatory semicolon

    if [[ ! "$query" =~ \;[[:space:]]*$ ]]; then
        echo "Error: SQL query must end with a semicolon (;)."
        return 1
    fi

    # Remove the final semicolon

    query="${query%;}"

    # ==========================================
    # 3. Parse SELECT and FROM
    # ==========================================

    local selected_columns
    local table_name
    local remaining_query

    if [[ ! "$query" =~ ^[[:space:]]*[Ss][Ee][Ll][Ee][Cc][Tt][[:space:]]+(.+)[[:space:]]+[Ff][Rr][Oo][Mm][[:space:]]+([a-zA-Z_][a-zA-Z0-9_]*)(.*)$ ]]; then
        echo "Error: Invalid SELECT query structure."
        return 1
    fi

    selected_columns="${BASH_REMATCH[1]}"
    table_name="${BASH_REMATCH[2]}"
    remaining_query="${BASH_REMATCH[3]}"

    # Trim selected columns

    selected_columns="${selected_columns#"${selected_columns%%[![:space:]]*}"}"
    selected_columns="${selected_columns%"${selected_columns##*[![:space:]]}"}"

    # ==========================================
    # 4. Validate table
    # ==========================================

    local data_file="$db_path/$table_name"
    local metadata_file="$db_path/${table_name}_metadata"

    if [[ ! -f "$data_file" || ! -f "$metadata_file" ]]; then
        echo "Error: Table '$table_name' does not exist."
        return 1
    fi

    # ==========================================
    # 5. Read table metadata
    # ==========================================

    local -a col_names=()
    local -a col_constraints=()
    local -a col_types=()
    local -a col_nullability=()

    local col_name
    local constraint
    local data_type
    local nullability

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
    # 6. Parse WHERE and ORDER BY
    # ==========================================

    local where_condition=""
    local order_clause=""
    local where_column=""
    local where_operator=""
    local where_value=""
    local remaining_clause=""
    local condition_column=""
    local condition_value=""
    local where_index=-1

    # Remove leading spaces from remaining query

    remaining_query="${remaining_query#"${remaining_query%%[![:space:]]*}"}"

    if [[ -n "$remaining_query" ]]; then

        # Check for WHERE clause

        if [[ "$remaining_query" =~ ^[Ww][Hh][Ee][Rr][Ee][[:space:]]+(.+)$ ]]; then

            remaining_clause="${BASH_REMATCH[1]}"

            # Separate WHERE condition from ORDER BY if present

            if [[ "$remaining_clause" =~ ^(.+)[[:space:]]+[Oo][Rr][Dd][Ee][Rr][[:space:]]+[Bb][Yy][[:space:]]+(.+)$ ]]; then

                where_condition="${BASH_REMATCH[1]}"
                order_clause="${BASH_REMATCH[2]}"

            else

                where_condition="$remaining_clause"

            fi

        # Check for ORDER BY without WHERE

        elif [[ "$remaining_query" =~ ^[Oo][Rr][Dd][Ee][Rr][[:space:]]+[Bb][Yy][[:space:]]+(.+)$ ]]; then

            order_clause="${BASH_REMATCH[1]}"

        else

            echo "Error: Invalid WHERE or ORDER BY clause."
            return 1

        fi

    fi

    # ==========================================
    # 7. Validate WHERE condition
    # ==========================================

    if [[ -n "$where_condition" ]]; then

        if [[ ! "$where_condition" =~ ^[[:space:]]*([a-zA-Z_][a-zA-Z0-9_]*)[[:space:]]*(\>=|\<=|!=|<>|=|>|<)[[:space:]]*(.+)[[:space:]]*$ ]]; then

            echo "Error: Invalid WHERE condition."
            echo "Supported operators: =, !=, <>, >, <, >=, <="
            return 1

        fi

        where_column="${BASH_REMATCH[1]}"
        where_operator="${BASH_REMATCH[2]}"
        where_value="${BASH_REMATCH[3]}"

        # Remove surrounding spaces

        where_value="${where_value#"${where_value%%[![:space:]]*}"}"
        where_value="${where_value%"${where_value##*[![:space:]]}"}"

        # Remove surrounding quotes from string values

        if [[ "$where_value" =~ ^\'(.*)\'$ ]]; then
            where_value="${BASH_REMATCH[1]}"
        elif [[ "$where_value" =~ ^\"(.*)\"$ ]]; then
            where_value="${BASH_REMATCH[1]}"
        fi

        # Find WHERE column index

        for i in "${!col_names[@]}"; do

            if [[ "${col_names[$i]}" == "$where_column" ]]; then
                where_index=$i
                break
            fi

        done

        if [[ "$where_index" -eq -1 ]]; then
            echo "Error: WHERE column '$where_column' does not exist."
            return 1
        fi

        # Validate numeric values for INT columns

        if [[ "${col_types[$where_index]}" == "INT" ]]; then

            if [[ ! "$where_value" =~ ^-?[0-9]+$ ]]; then
                echo "Error: Column '$where_column' requires an integer value."
                return 1
            fi

        fi

    fi

    # ==========================================
    # 8. Validate SELECT columns
    # ==========================================

    local -a selected_indexes=()
    local -a requested_columns=()

    local requested_column
    local column_found
    local column_index

    if [[ "$selected_columns" == "*" ]]; then

        for i in "${!col_names[@]}"; do
            selected_indexes+=("$i")
            requested_columns+=("${col_names[$i]}")
        done

    else

        IFS=',' read -r -a requested_list <<< "$selected_columns"

        for requested_column in "${requested_list[@]}"; do

            # Trim spaces

            requested_column="${requested_column#"${requested_column%%[![:space:]]*}"}"
            requested_column="${requested_column%"${requested_column##*[![:space:]]}"}"

            if [[ -z "$requested_column" ]]; then
                echo "Error: Invalid column list."
                return 1
            fi

            column_found=false
            column_index=-1

            for i in "${!col_names[@]}"; do

                if [[ "${col_names[$i]}" == "$requested_column" ]]; then
                    column_found=true
                    column_index=$i
                    break
                fi

            done

            if [[ "$column_found" == false ]]; then
                echo "Error: Column '$requested_column' does not exist."
                return 1
            fi

            # Prevent duplicate selected columns

            for i in "${selected_indexes[@]}"; do

                if [[ "$i" -eq "$column_index" ]]; then
                    echo "Error: Duplicate column '$requested_column'."
                    return 1
                fi

            done

            selected_indexes+=("$column_index")
            requested_columns+=("$requested_column")

        done

    fi

    # ==========================================
    # 9. Validate ORDER BY columns
    # ==========================================

    local -a order_indexes=()
    local -a order_directions=()

    local order_item
    local order_column
    local order_direction
    local order_found

    if [[ -n "$order_clause" ]]; then

        IFS=',' read -r -a order_list <<< "$order_clause"

        for order_item in "${order_list[@]}"; do

            order_item="${order_item#"${order_item%%[![:space:]]*}"}"
            order_item="${order_item%"${order_item##*[![:space:]]}"}"

            if [[ ! "$order_item" =~ ^([a-zA-Z_][a-zA-Z0-9_]*)([[:space:]]+([Aa][Ss][Cc]|[Dd][Ee][Ss][Cc]))?$ ]]; then
                echo "Error: Invalid ORDER BY expression '$order_item'."
                return 1
            fi

            order_column="${BASH_REMATCH[1]}"
            order_direction="${BASH_REMATCH[3]}"

            if [[ "${order_direction^^}" == "DESC" ]]; then
                order_direction="DESC"
            else
                order_direction="ASC"
            fi

            order_found=false

            for i in "${!col_names[@]}"; do

                if [[ "${col_names[$i]}" == "$order_column" ]]; then

                    order_indexes+=("$i")
                    order_directions+=("$order_direction")

                    order_found=true
                    break

                fi

            done

            if [[ "$order_found" == false ]]; then
                echo "Error: ORDER BY column '$order_column' does not exist."
                return 1
            fi

        done

    fi

    # ==========================================
    # 10. Filter records using WHERE
    # ==========================================

    local temp_file

    temp_file=$(mktemp) || {
        echo "Error: Could not create temporary file."
        return 1
    }

    local record
    local field_value
    local matches=false
    local left_number
    local right_number

    while IFS= read -r record || [[ -n "$record" ]]; do

        [[ -z "$record" ]] && continue

        local -a fields=()

        IFS=: read -r -a fields <<< "${record}__SQL_END__"

        fields[$((${#fields[@]} - 1))]="${fields[$((${#fields[@]} - 1))]%__SQL_END__}"

        # No WHERE condition: include every record

        if [[ -z "$where_condition" ]]; then

            echo "$record" >> "$temp_file"
            continue

        fi

        field_value="${fields[$where_index]}"
        matches=false

        # Compare integer values numerically

        if [[ "${col_types[$where_index]}" == "INT" ]]; then

            if [[ ! "$field_value" =~ ^-?[0-9]+$ ]]; then
                continue
            fi

            left_number=$field_value
            right_number=$where_value

            case "$where_operator" in
                "=")
                    (( left_number == right_number )) && matches=true
                    ;;
                "!="|"<>" )
                    (( left_number != right_number )) && matches=true
                    ;;
                ">")
                    (( left_number > right_number )) && matches=true
                    ;;
                "<")
                    (( left_number < right_number )) && matches=true
                    ;;
                ">=")
                    (( left_number >= right_number )) && matches=true
                    ;;
                "<=")
                    (( left_number <= right_number )) && matches=true
                    ;;
            esac

        # Compare other values as strings

        else

            case "$where_operator" in
                "=")
                    [[ "$field_value" == "$where_value" ]] && matches=true
                    ;;
                "!="|"<>" )
                    [[ "$field_value" != "$where_value" ]] && matches=true
                    ;;
                ">")
                    [[ "$field_value" > "$where_value" ]] && matches=true
                    ;;
                "<")
                    [[ "$field_value" < "$where_value" ]] && matches=true
                    ;;
                ">=")
                    [[ "$field_value" == "$where_value" || "$field_value" > "$where_value" ]] && matches=true
                    ;;
                "<=")
                    [[ "$field_value" == "$where_value" || "$field_value" < "$where_value" ]] && matches=true
                    ;;
            esac

        fi

        if [[ "$matches" == true ]]; then
            echo "$record" >> "$temp_file"
        fi

    done < "$data_file"

    # ==========================================
    # 11. Apply ORDER BY
    # ==========================================

    if [[ ${#order_indexes[@]} -gt 0 ]]; then

        local -a sort_arguments=()

        sort_arguments=(-s -t ':')

        # Add sort keys in reverse order.
        # Stable sorting preserves the priority of earlier columns.

        for ((i=${#order_indexes[@]}-1; i>=0; i--)); do

            local sort_field=$((order_indexes[$i] + 1))
            local sort_options=""

            if [[ "${col_types[${order_indexes[$i]}]}" == "INT" ]]; then
                sort_options="n"
            fi

            if [[ "${order_directions[$i]}" == "DESC" ]]; then
                sort_options="${sort_options}r"
            fi

            sort_arguments+=("-k${sort_field},${sort_field}${sort_options}")

        done

        sort "${sort_arguments[@]}" "$temp_file" -o "$temp_file"

    fi

    # ==========================================
    # 12. Display query results
    # ==========================================

    echo
    echo "========== QUERY RESULTS =========="

    for requested_column in "${requested_columns[@]}"; do
        printf "%-20s" "$requested_column"
    done

    echo
    echo "------------------------------------------------------------"

    local row_count=0

    while IFS= read -r record || [[ -n "$record" ]]; do

        [[ -z "$record" ]] && continue

        local -a fields=()

        IFS=: read -r -a fields <<< "${record}__SQL_END__"

        fields[$((${#fields[@]} - 1))]="${fields[$((${#fields[@]} - 1))]%__SQL_END__}"

        for i in "${selected_indexes[@]}"; do
            printf "%-20s" "${fields[$i]}"
        done

        echo

        ((row_count++))

    done < "$temp_file"

    echo "------------------------------------------------------------"
    echo "Total records: $row_count"

    rm -f "$temp_file"

}

