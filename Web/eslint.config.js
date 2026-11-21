import js from '@eslint/js'
import prettier from 'eslint-config-prettier'
import reactHooks from 'eslint-plugin-react-hooks'
import reactRefresh from 'eslint-plugin-react-refresh'
import { defineConfig, globalIgnores } from 'eslint/config'
import globals from 'globals'
import tseslint from 'typescript-eslint'

export default defineConfig([
    globalIgnores(['dist', 'node_modules']),
    {
        files: ['**/*.{ts,tsx}'],
        extends: [
            js.configs.recommended,
            tseslint.configs.strict,
            reactHooks.configs.flat['recommended-latest'],
            reactRefresh.configs.vite,
        ],
        languageOptions: {
            globals: globals.browser,
        },
        rules: {
            // CLAUDE.md: no force unwraps outside tests.
            '@typescript-eslint/no-non-null-assertion': 'error',
            'no-restricted-imports': [
                'error',
                {
                    paths: [
                        {
                            name: 'zod',
                            message:
                                "Import { z } from '@/api/zod', which turns off Zod's eval probe for the Content Security Policy.",
                        },
                    ],
                },
            ],
        },
    },
    {
        files: ['src/api/zod.ts'],
        rules: { 'no-restricted-imports': 'off' },
    },
    {
        files: ['**/*.test.{ts,tsx}', 'e2e/**/*.ts'],
        rules: {
            '@typescript-eslint/no-non-null-assertion': 'off',
        },
    },
    {
        // shadcn/ui components export their variant helpers next to the component.
        files: ['src/components/ui/**/*.tsx'],
        rules: {
            'react-refresh/only-export-components': 'off',
        },
    },
    {
        files: ['*.config.ts', 'e2e/**/*.ts'],
        languageOptions: {
            globals: globals.node,
        },
    },
    // Formatting is Prettier's job; turn off rules that disagree with it.
    prettier,
])
