table_name=$1
if [[ -z "$db_path" || ! -d "$db_path" ]]; then
    echo "Error: No database is selected or database does not exist."
    exit 1
fi
    
if [[ -z "$table_name" ]]; then
    echo "Error: Table name cannot be empty."
    exit 1
    
elif [[ ! "$table_name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
    echo "Error: Invalid table name."
		exit 1
		
elif [[ -e "$db_path/$table_name" ]]; then
    echo "Error: Table already exists. Enter another name."
    exit 1
    
fi

read -ra col_names <<< "$2"
read -ra col_types <<< "$3"
read -ra col_constraints <<< "$4"
read -ra col_nullability <<< "$5"

# Validate column name
for col_name in "${col_names[@]}"
do
	if [[ -z "$col_name" ]]; then
	    echo "Error: ${col_name} name cannot be empty."
	    continue
	fi

	if [[ ! "$col_name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
	    echo "Error: ${col_name} Invalid column name."
	    continue
	fi
done
 
# Validate datatypes
for col_datatype in "${col_datatypes[@]}"
do
    data_type=${data_type,,}
    if [[ $data_type != "char" && $data_type != "int" ]]; then
        echo "Error: ${data_type} Invalid datatype."
    else
        break
    fi
done 

# Validate that a primary key exist
pk_found=false
for col_pk in "${col_constraints[@]}"
do
	echo "$col_pk"
	if [[ "$col_pk" == "primary_key" ]]
	then
		pk_found=true
	fi
done  

if [[ "$pk_found" == false ]]
then
	echo "Table must have a primary key"
	exit 1
fi

# ==========================================
# 10. Write table information to file
# ==========================================

metadata_file="$db_path/${table_name}_metadata"
temp_file=""

# create table's data file
touch "$db_path/${table_name}"

# Prevent overwriting an existing table
if [[ -e "$metadata_file" ]]; then
    echo "Error: Table already exists."
    exit 1
fi

temp_file=$(mktemp "$db_path/.table_tmp.XXXXXX") || {
    echo "Error: Could not create temporary table file."
    exit 1
}

for i in "${!col_names[@]}"; do

    printf '%s:%s:%s:%s::\n' \
        "${col_names[$i]}" \
        "${col_constraints[$i]}" \
        "${col_types[$i]}" \
        "${col_nullability[$i]}" >> "$temp_file"

done

if ! mv -- "$temp_file" "$metadata_file" 2> /dev/zero; then
    rm -f -- "$temp_file"
    echo "Error: Could not save table."
    exit 1
fi

# ==========================================
# 11. Success message
# ==========================================

echo
echo "===================================="
echo "Table created successfully!"
echo "Database : $dbname"
echo "Table    : $table_name"
echo "Columns  : ${#col_names[@]}"
echo "===================================="

        
							# create table employees(emp_id int primary_key, emp_name char not_null, salary int);

    



