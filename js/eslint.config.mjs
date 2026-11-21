import antfu from '@antfu/eslint-config';

export default antfu({
  typescript: {
    parserOptions: {
      project: './tsconfig.json',
    },
  },
  stylistic: {
    semi: true,
  },
  rules: {
    'style/multiline-ternary': ['off'],
    'style/generator-star-spacing': ['off'],
    'antfu/top-level-function': ['off'],
    'jsonc/sort-keys': ['off'],
  },
}, {
  files: ['**/*.ts'],
  rules: {
    'ts/consistent-type-definitions': ['error', 'type'],
    '@typescript-eslint/return-await': ['error', 'error-handling-correctness-only'],
  },
});
