#!/bin/bash

# Example: Batch process multiple files

set -e

COORDINATOR_URL="${COORDINATOR_URL:-http://localhost:8080}"

echo "=== Batch Processing Example ==="
echo ""

# Create sample Python files for testing
mkdir -p /tmp/test-files

cat > /tmp/test-files/calculator.py << 'EOF'
def add(a, b):
    return a + b

def subtract(a, b):
    return a - b

def multiply(a, b):
    return a * b

def divide(a, b):
    if b == 0:
        raise ValueError("Cannot divide by zero")
    return a / b
EOF

cat > /tmp/test-files/greeter.py << 'EOF'
def greet(name):
    if not name:
        raise ValueError("Name cannot be empty")
    return f"Hello, {name}!"

def farewell(name):
    return f"Goodbye, {name}!"
EOF

echo "Created sample files for testing"
echo ""

# Array to store task IDs
declare -a TASK_IDS

# Submit multiple tasks
FILES=("/tmp/test-files/calculator.py" "/tmp/test-files/greeter.py")
TASKS=("code_review" "test_generation")

for i in "${!FILES[@]}"; do
    FILE="${FILES[$i]}"
    TASK="${TASKS[$i]}"

    echo "Submitting $TASK for $(basename $FILE)..."

    CONTENT=$(cat "$FILE")

    PAYLOAD=$(jq -n \
        --arg type "$TASK" \
        --arg file_path "$FILE" \
        --arg content "$CONTENT" \
        '{
            type: $type,
            input: {
                file_path: $file_path,
                content: $content
            },
            priority: "normal"
        }')

    RESPONSE=$(curl -s -X POST "$COORDINATOR_URL/api/v1/tasks" \
        -H "Content-Type: application/json" \
        -d "$PAYLOAD")

    TASK_ID=$(echo "$RESPONSE" | jq -r '.task_id')
    TASK_IDS+=("$TASK_ID")
    echo "  Task ID: $TASK_ID"
done

echo ""
echo "Submitted ${#TASK_IDS[@]} tasks"
echo ""

# Poll all tasks
echo "Waiting for all tasks to complete..."
COMPLETED=0
TIMEOUT=180
ELAPSED=0

while [ $COMPLETED -lt ${#TASK_IDS[@]} ] && [ $ELAPSED -lt $TIMEOUT ]; do
    COMPLETED=0

    for TASK_ID in "${TASK_IDS[@]}"; do
        STATUS_RESPONSE=$(curl -s "$COORDINATOR_URL/api/v1/tasks/$TASK_ID")
        STATUS=$(echo "$STATUS_RESPONSE" | jq -r '.status')

        if [ "$STATUS" = "completed" ] || [ "$STATUS" = "error" ]; then
            ((COMPLETED++))
        fi
    done

    if [ $COMPLETED -lt ${#TASK_IDS[@]} ]; then
        echo -n "."
        sleep 2
        ELAPSED=$((ELAPSED + 2))
    fi
done

echo ""
echo ""
echo "=== Results ==="

for i in "${!TASK_IDS[@]}"; do
    TASK_ID="${TASK_IDS[$i]}"
    FILE=$(basename "${FILES[$i]}")

    echo ""
    echo "--- $FILE ---"

    STATUS_RESPONSE=$(curl -s "$COORDINATOR_URL/api/v1/tasks/$TASK_ID")
    STATUS=$(echo "$STATUS_RESPONSE" | jq -r '.status')

    echo "Status: $STATUS"

    if [ "$STATUS" = "completed" ]; then
        echo "Result summary:"
        echo "$STATUS_RESPONSE" | jq -r '.result.summary // .result.overall_score // "Success"'
        echo ""
        echo "Metrics:"
        echo "$STATUS_RESPONSE" | jq '.metrics'
    else
        echo "Error or incomplete"
    fi
done

echo ""
echo "=== Batch Processing Complete ==="
echo ""
echo "Check queue status:"
echo "  curl $COORDINATOR_URL/api/v1/queues | jq '.'"
