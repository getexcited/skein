#!/bin/bash

# Example: Generate documentation for code

set -e

COORDINATOR_URL="${COORDINATOR_URL:-http://localhost:8080}"
FILE_PATH="$1"

if [ -z "$FILE_PATH" ]; then
    echo "Usage: $0 <file_path>"
    echo ""
    echo "Example:"
    echo "  $0 coordinator/app.py"
    exit 1
fi

if [ ! -f "$FILE_PATH" ]; then
    echo "Error: File not found: $FILE_PATH"
    exit 1
fi

echo "=== Documentation Generation Task ==="
echo "File: $FILE_PATH"
echo ""

FILE_CONTENT=$(cat "$FILE_PATH")

PAYLOAD=$(jq -n \
    --arg file_path "$FILE_PATH" \
    --arg content "$FILE_CONTENT" \
    '{
        type: "documentation",
        input: {
            file_path: $file_path,
            content: $content,
            doc_type: "api_reference",
            context: "Generate comprehensive API documentation with examples."
        },
        priority: "normal"
    }')

echo "Submitting documentation task..."
RESPONSE=$(curl -s -X POST "$COORDINATOR_URL/api/v1/tasks" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD")

TASK_ID=$(echo "$RESPONSE" | jq -r '.task_id')
echo "Task ID: $TASK_ID"
echo ""

echo "Generating documentation..."
for i in {1..60}; do
    sleep 2
    STATUS_RESPONSE=$(curl -s "$COORDINATOR_URL/api/v1/tasks/$TASK_ID")
    STATUS=$(echo "$STATUS_RESPONSE" | jq -r '.status')

    if [ "$STATUS" = "completed" ]; then
        echo "✓ Documentation generated!"
        echo ""
        echo "=== Generated Documentation ==="
        echo "$STATUS_RESPONSE" | jq -r '.result.content // .result'

        # Save to file
        DOC_FILE="${FILE_PATH%.py}_API.md"
        echo "$STATUS_RESPONSE" | jq -r '.result.content // .result' > "$DOC_FILE"
        echo ""
        echo "Documentation saved to: $DOC_FILE"
        exit 0
    elif [ "$STATUS" = "error" ]; then
        echo "✗ Documentation generation failed!"
        echo "$STATUS_RESPONSE" | jq '.error'
        exit 1
    fi

    echo -n "."
done

echo ""
echo "Timeout. Check status:"
echo "  curl $COORDINATOR_URL/api/v1/tasks/$TASK_ID"
