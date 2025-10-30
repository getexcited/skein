#!/bin/bash

# Example: Submit code review task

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

# Check if file exists
if [ ! -f "$FILE_PATH" ]; then
    echo "Error: File not found: $FILE_PATH"
    exit 1
fi

echo "=== Code Review Task ==="
echo "File: $FILE_PATH"
echo ""

# Read file content
FILE_CONTENT=$(cat "$FILE_PATH")

# Create payload
PAYLOAD=$(jq -n \
    --arg file_path "$FILE_PATH" \
    --arg content "$FILE_CONTENT" \
    '{
        type: "code_review",
        input: {
            file_path: $file_path,
            content: $content,
            context: "Review this code for quality, security, and best practices."
        },
        priority: "normal"
    }')

# Submit task
echo "Submitting code review task..."
RESPONSE=$(curl -s -X POST "$COORDINATOR_URL/api/v1/tasks" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD")

TASK_ID=$(echo "$RESPONSE" | jq -r '.task_id')
echo "Task ID: $TASK_ID"
echo ""

# Poll for result
echo "Waiting for review..."
for i in {1..60}; do
    sleep 2
    STATUS_RESPONSE=$(curl -s "$COORDINATOR_URL/api/v1/tasks/$TASK_ID")
    STATUS=$(echo "$STATUS_RESPONSE" | jq -r '.status')

    if [ "$STATUS" = "completed" ]; then
        echo "✓ Code review completed!"
        echo ""
        echo "=== Review Results ==="
        echo "$STATUS_RESPONSE" | jq '.result'
        exit 0
    elif [ "$STATUS" = "error" ]; then
        echo "✗ Review failed!"
        echo "$STATUS_RESPONSE" | jq '.error'
        exit 1
    fi

    echo -n "."
done

echo ""
echo "Timeout waiting for review. Check status:"
echo "  curl $COORDINATOR_URL/api/v1/tasks/$TASK_ID"
