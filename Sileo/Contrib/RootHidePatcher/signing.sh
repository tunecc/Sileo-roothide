# ldid reports CPU type and subtype, including ABI variants such as arm64e.
# Record each slice separately so a successful re-sign cannot mask a lost slice.
capture_signature() {
    local file=$1 prefix=$2 row cpu
    ldid -a "$file" > "$prefix.arches" || return 1
    [[ -s "$prefix.arches" ]] || return 1
    while IFS= read -r row; do
        [[ "$row" =~ ^cpu=(0x[0-9a-fA-F]+:0x[0-9a-fA-F]+)$ ]] || return 1
        cpu=${BASH_REMATCH[1]}
        ldid "-A$cpu" -e "$file" > "$prefix.$cpu.plist" || return 1
    done < "$prefix.arches"
}

snapshot_entitlements() {
    capture_signature "$1" "$3/original"
}

sign_preserving_entitlements() {
    local file=$1 directory=$2 row cpu first= identical=true
    while IFS= read -r row; do
        cpu=${row#cpu=}
        if [[ -z "$first" ]]; then first="$directory/original.$cpu.plist"; fi
        if ! cmp -s "$first" "$directory/original.$cpu.plist"; then identical=false; fi
    done < "$directory/original.arches"
    if [[ "$identical" == false ]]; then
        # Merge mode reads each slice's own embedded entitlements.
        ldid -Hsha256 -M -S "$file" || return 1
    elif [[ -s "$first" ]]; then
        ldid -Hsha256 "-S$first" "$file" || return 1
    else
        ldid -Hsha256 -S "$file" || return 1
    fi
    capture_signature "$file" "$directory/result" || return 1
    cmp -s "$directory/original.arches" "$directory/result.arches" || return 1
    while IFS= read -r row; do
        cpu=${row#cpu=}
        cmp -s "$directory/original.$cpu.plist" "$directory/result.$cpu.plist" || {
            echo "Entitlements changed during conversion ($cpu): $file" >&2
            return 1
        }
    done < "$directory/original.arches"
}
