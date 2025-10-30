#!/bin/bash

# Submit a task to the Goose Multi-Agent Factory
# Usage: ./submit-task.sh <task_type> <file_path>

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

COORDINATOR_URL="${COORDINATOR_URL:-http://localhost:8080}"
TASK_TYPE="$1"
FILE_PATH="$2"

# Validate arguments
if [ -z "$TASK_TYPE" ] || [ -z "$FILE_PATH" ]; then
    echo -e "${RED}Error: Missing required arguments${NC}"
    echo ""
    echo "Usage: $0 <task_type> <file_path>"
    echo ""
    echo "Task types:"
    echo "  code_review      - Review code quality"
    echo "  test_generation  - Generate unit tests"
    echo "  documentation    - Create documentation"
    echo ""
    echo "Example:"
    echo "  $0 code_review src/main.py"
    exit 1
fi

# Check if file exists
if [ ! -f "$FILE_PATH" ]; then
    echo -e "${RED}Error: File not found: $FILE_PATH${NC}"
    exit 1
fi

# Read file content
FILE_CONTENT=$(cat "$FILE_PATH")

# Detect language from file extension
EXTENSION="${FILE_PATH##*.}"
case "$EXTENSION" in
    py) LANGUAGE="python" ;;
    js) LANGUAGE="javascript" ;;
    ts) LANGUAGE="typescript" ;;
    java) LANGUAGE="java" ;;
    go) LANGUAGE="go" ;;
    rs) LANGUAGE="rust" ;;
    *) LANGUAGE="text" ;;
esac

echo -e "${YELLOW}Submitting task...${NC}"
echo "Type: $TASK_TYPE"
echo "File: $FILE_PATH"
echo "Language: $LANGUAGE"
echo ""

# Create JSON payload
PAYLOAD=$(jq -n \
    --arg type "$TASK_TYPE" \
    --arg file_path "$FILE_PATH" \
    --arg content "$FILE_CONTENT" \
    --arg language "$LANGUAGE" \
    '{
        type: $type,
        input: {
            file_path: $file_path,
            content: $content,
            language: $language
        },
        priority: "normal"
    }')

# Submit task
RESPONSE=$(curl -s -X POST "$COORDINATOR_URL/api/v1/tasks" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD")

# Check for errors
if echo "$RESPONSE" | jq -e '.error' > /dev/null 2>&1; then
    echo -e "${RED}Error submitting task:${NC}"
    echo "$RESPONSE" | jq '.'
    exit 1
fi

# Extract task ID
TASK_ID=$(echo "$RESPONSE" | jq -r '.task_id')

echo -e "${GREEN}✓ Task submitted successfully!${NC}"
echo "Task ID: $TASK_ID"
echo ""

# Poll for result
echo "Waiting for result..."
TIMEOUT=120 # 2 minutes
ELAPSED=0
POLL_INTERVAL=2

while [ $ELAPSED -lt $TIMEOUT ]; do
    STATUS_RESPONSE=$(curl -s "$COORDINATOR_URL/api/v1/tasks/$TASK_ID")

    STATUS=$(echo "$STATUS_RESPONSE" | jq -r '.status')

    case "$STATUS" in
        "completed")
            echo -e "${GREEN}✓ Task completed!${NC}"
            echo ""
            echo "Result:"
            echo "$STATUS_RESPONSE" | jq '.result'
            exit 0
            ;;
        "error")
            echo -e "${RED}✗ Task failed!${NC}"
            echo ""
            echo "Error:"
            echo "$STATUS_RESPONSE" | jq '.error'
            exit 1
            ;;
        "processing")
            echo -n "."
            ;;
        "queued")
            echo -n "-"
            ;;
    esac

    sleep $POLL_INTERVAL
    ELAPSED=$((ELAPSED + POLL_INTERVAL))
done

echo ""
echo -e "${YELLOW}Timeout waiting for result${NC}"
echo "Task is still processing. Check status with:"
echo "  curl $COORDINATOR_URL/api/v1/tasks/$TASK_ID"
exit 1
