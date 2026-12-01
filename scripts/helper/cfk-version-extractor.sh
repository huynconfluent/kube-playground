#!/bin/bash

# This script is going to scrape our public documentation for the CFK Operator Version to Chart Mapping and store it in a json file.

if [ -z "$BASE_DIR" ]; then
    echo "Please export BASE_DIR=\$(pwd)"
    exit 1
fi

REQUIRED_PKG="curl jq"
URL="https://docs.confluent.io/operator/current/co-supported-environments.html#co-long-image-tags"
SECTION_ID="co-long-image-tags"
GEN_DIR="$BASE_DIR/generated/cfk_version"
TEMP_JSON="$GEN_DIR/version_mapping.json.tmp"
VERSION_JSON="$GEN_DIR/version_mapping.json"

# check for prerequisites
for PKG in $REQUIRED_PKG; do
    if [ -z "$(which ${PKG})" ]; then
        printf "REQUIRED: %s" "${PKG}"
        printf "\nPlease install %s" "${PKG}"
        printf "\nUsing Brew:"
        printf "\n\tbrew install %s" "${PKG}"
        exit 1
    fi
done

printf "Extracting Version mapping from %s\n" "$URL"
echo "--------------------------------------------------------"

mkdir -p "$GEN_DIR"
cp "$BASE_DIR/configs/cfk/version_mapping.json" "$VERSION_JSON"

# Isolate the first <table> inside the "co-long-image-tags" section, then emit one row per line
# with cells tab-separated. Columns: CFK Operator Version | CFK Image Tag | CRD App Version | CRD Chart Version
PAGE=$(curl -sL "${URL%%#*}" | \
  tr -d '\n\r' | \
  sed -E "s/^.*id=\"${SECTION_ID}\"//" | \
  sed -E 's/<\/table>.*$//' | \
  sed -E 's/^.*<tbody>//' | \
  sed -E 's/<\/tr>/\n/g' | \
  sed -E 's/<\/td>/\t/g' | \
  awk -F'\t' '
    {
      # Strip remaining HTML tags (<tr>, <td>, <p>) and whitespace from the first two columns
      operator_version = $1
      image_tag = $2
      gsub(/<[^>]*>/, "", operator_version)
      gsub(/<[^>]*>/, "", image_tag)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", operator_version)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", image_tag)

      # Only keep rows that look like versions (e.g. 3.4.1 -> 0.2038.24)
      if (operator_version ~ /^[0-9]+\.[0-9]+\.[0-9]+$/ && image_tag ~ /^[0-9]+\.[0-9]+\.[0-9]+$/) {
        printf "%s:%s\n", operator_version, image_tag
      }
    }
')

if [ -z "$PAGE" ]; then
    printf "Scrapping failed, exiting...\n"
    exit 1
fi

while IFS= read -r line; do
   cp $VERSION_JSON $TEMP_JSON 
    # Check if the line is not empty before processing
    if [[ -n "$line" ]]; then
        # Process the line here. Example: print the line and its length.
        line_length=${#line}
        #echo "[PROCESSED] Line: \"$line\" (Length: $line_length)"
        CFK_VERSION=$(echo $line | awk -F ':' '{ print $1 }')
        IMAGE_VERSION=$(echo $line | awk -F ':' '{ print $2 }')
        jq --arg KEY "$CFK_VERSION" --arg VALUE "$IMAGE_VERSION" '.[$KEY] = $VALUE' "$TEMP_JSON" > "$VERSION_JSON"
    fi
    
done <<< "$PAGE"

# sort by CFK version (newest first) so newly scraped versions aren't appended to the bottom
cp "$VERSION_JSON" "$TEMP_JSON"
jq 'to_entries | sort_by(.key | split(".") | map(tonumber)) | reverse | from_entries' "$TEMP_JSON" > "$VERSION_JSON"
rm -f "$TEMP_JSON"

# compare hash with offline
if [ "$(md5sum $VERSION_JSON | awk '{print $1}')" == "$(md5sum $BASE_DIR/configs/cfk/version_mapping.json | awk '{print $1}')" ]; then
    printf "Extracted version matches local version\n"
else
    printf "Extracted version does not match local version\nConsider replacing local version with extracted version\n"
    # display contents
    cat "$GEN_DIR/version_mapping.json"
fi
echo "--------------------------------------------------------"
echo "Scraping Complete."
