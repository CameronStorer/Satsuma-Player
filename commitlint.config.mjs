/** @type {import('@commitlint/types').UserConfig} */
const config = {
    extends: ['@commitlint/config-conventional'],
    rules: {
        'scope-enum': [
            2,
            'always',
            ['ci', 'deps', 'docs', 'flutter', 'library', 'player', 'release', 'server', 'servers', 'settings', 'sync', 'theme', 'ui'],
        ],
        'scope-case': [2, 'always', 'kebab-case'],
        'subject-case': [2, 'never', ['pascal-case', 'upper-case']],
        'body-max-line-length': [0],
    },
};

export default config;
