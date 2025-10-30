# Test Generation Task

## File Information

**File Path:** {{file_path}}
**Language:** {{language}}
**Testing Framework:** {{framework}}

## Code to Test

```{{language}}
{{code_content}}
```

## Additional Context

{{#if context}}
{{context}}
{{else}}
No additional context provided.
{{/if}}

## Requirements

Please generate comprehensive unit tests for the code above that:

1. Cover all public functions/methods
2. Include normal/happy path scenarios
3. Test edge cases and boundary conditions
4. Test error handling and exceptions
5. Use appropriate mocks for dependencies
6. Follow the testing framework's best practices

Provide complete, runnable test code with:
- All necessary imports
- Proper test class/suite structure
- Clear test names and docstrings
- Appropriate fixtures or setup if needed
- Comments explaining complex test scenarios

The tests should be copy-pasteable and ready to run.
