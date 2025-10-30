#!/bin/bash

# Example: Generate unit tests for code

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

echo "=== Test Generation Task ==="
echo "File: $FILE_PATH"
echo ""

FILE_CONTENT=$(cat "$FILE_PATH")

# Detect testing framework based on file extension
EXTENSION="${FILE_PATH##*.}"
case "$EXTENSION" in
    py) FRAMEWORK="pytest" ;;
    js|ts) FRAMEWORK="jest" ;;
    java) FRAMEWORK="junit" ;;
    go) FRAMEWORK="testing" ;;
    *) FRAMEWORK="standard" ;;
esac

PAYLOAD=$(jq -n \
    --arg file_path "$FILE_PATH" \
    --arg content "$FILE_CONTENT" \
    --arg framework "$FRAMEWORK" \
    '{
        type: "test_generation",
        input: {
            file_path: $file_path,
            content: $content,
            framework: $framework,
            context: "Generate comprehensive unit tests covering normal cases, edge cases, and error handling."
        },
        priority: "normal"
    }')

echo "Submitting test generation task..."
RESPONSE=$(curl -s -X POST "$COORDINATOR_URL/api/v1/tasks" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD")

TASK_ID=$(echo "$RESPONSE" | jq -r '.task_id')
echo "Task ID: $TASK_ID"
echo ""

echo "Generating tests (this may take 30-60 seconds)..."
for i in {1..90}; do
    sleep 2
    STATUS_RESPONSE=$(curl -s "$COORDINATOR_URL/api/v1/tasks/$TASK_ID")
    STATUS=$(echo "$STATUS_RESPONSE" | jq -r '.status')

    if [ "$STATUS" = "completed" ]; then
        echo "✓ Tests generated!"
        echo ""
        echo "=== Generated Tests ==="
        echo "$STATUS_RESPONSE" | jq -r '.result.content // .result'

        # Save to file
        TEST_FILE="test_${FILE_PATH##*/}"
        echo "$STATUS_RESPONSE" | jq -r '.result.content // .result' > "$TEST_FILE"
        echo ""
        echo "Tests saved to: $TEST_FILE"
        exit 0
    elif [ "$STATUS" = "error" ]; then
        echo "✗ Test generation failed!"
        echo "$STATUS_RESPONSE" | jq '.error'
        exit 1
    fi

    echo -n "."
done

echo ""
echo "Timeout. Check status:"
echo "  curl $COORDINATOR_URL/api/v1/tasks/$TASK_ID"
