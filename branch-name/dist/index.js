import { fileURLToPath } from 'node:url';
import { readFileSync } from 'node:fs';

// The org's commit-types.txt at the root of this repository. A source file
// under src/<directory>/ and a bundle under <action>/dist/ both sit two levels
// below it.
const commitTypesFile = new URL('../../commit-types.txt', import.meta.url);
// A line that awk's /^[[:space:]]*#/ skips as a comment.
const commentLine = /^[ \t\n\v\f\r]*#/;
// Column 1 of every row that is not blank and is not a comment, as
// awk '!/^[[:space:]]*#/ && NF { print $1 }' reads it.
function typeNames(text) {
    return text
        .split('\n')
        .filter((line) => !commentLine.test(line))
        .map((line) => line.split(/[ \t]+/).find((field) => field !== ''))
        .filter((field) => field !== undefined);
}

// A control character could end the log line and start a workflow command on
// the next, so each is replaced by a space.
function printable(text) {
    return text.replaceAll(/\p{Cc}/gu, ' ');
}
// A line of the step log; an error line is a workflow command that also makes
// an annotation.
const actionLog = {
    info: (message) => {
        process.stdout.write(`${printable(message)}\n`);
    },
    error: (message) => {
        process.stdout.write(`::error::${printable(message)}\n`);
    }
};
// The runner passes the input <name> of a JavaScript action as the environment
// variable INPUT_<NAME>, upper-cased with spaces replaced by underscores.
function input(name) {
    return process.env[`INPUT_${name.replaceAll(' ', '_').toUpperCase()}`] ?? '';
}
function messageOf(error) {
    return error instanceof Error ? error.message : String(error);
}
// The file's text, or undefined after logging why it could not be read.
function readText(path, log) {
    try {
        return readFileSync(path, 'utf8');
    }
    catch (error) {
        log.error(`cannot read ${path}: ${messageOf(error)}`);
        return undefined;
    }
}

// The exit code: 0 valid or exempt, 1 not following the convention, 2 the
// inputs cannot be used.
function checkBranch(inputs, log) {
    const { branch, exemptPattern, typesFile } = inputs;
    if (branch === '') {
        log.error('no branch name given');
        return 2;
    }
    let types = inputs.types;
    if (types === '') {
        const text = readText(typesFile, log);
        if (text === undefined) {
            return 2;
        }
        types = typeNames(text).join('|');
        if (types === '') {
            log.error(`no commit types found in ${typesFile}`);
            return 2;
        }
    }
    // A pattern that does not compile fails closed, never as a skipped check.
    for (const pattern of [types, exemptPattern]) {
        const refusal = patternRefusal(pattern);
        if (refusal !== undefined) {
            log.error(`invalid regex in types/exempt-pattern: ${pattern} (${refusal})`);
            return 2;
        }
    }
    if (exemptPattern !== '' && anyLineMatches(exemptPattern, branch)) {
        log.info(`Exempt automation branch: ${branch}`);
        return 0;
    }
    if (!anyLineMatches(`^(${types})/[0-9]+-[a-z0-9-]+$`, branch)) {
        log.error(`Branch "${branch}" does not match <type>/<issue#>-<short-kebab-summary> (e.g. ci/14-protected-trunk)`);
        log.info(`Accepted types: ${types.replaceAll('|', ', ')}`);
        return 1;
    }
    log.info(`OK: ${branch}`);
    return 0;
}
// Why the pattern cannot be used, or undefined when it can.
function patternRefusal(pattern) {
    // JavaScript reads [:alpha:] as a set of six characters, not as a class, so
    // a pattern written for grep -E would silently match something else.
    const posixClass = /\[:[a-z]+:\]/.exec(pattern);
    if (posixClass !== null) {
        return `${posixClass[0]} is a POSIX class, which a JavaScript regex does not have: write a class such as [A-Za-z0-9]`;
    }
    // grep split a pattern at a line break into alternatives; a JavaScript
    // regex would match the break itself, so the pattern changes meaning.
    if (/\p{Cc}/u.test(pattern)) {
        return 'the pattern holds a control character such as a line break: write it on one line';
    }
    try {
        // The u flag refuses what grep -E and a plain JavaScript regex read
        // differently, such as [] at the start of a class or x{,3}.
        new RegExp(pattern, 'u');
        return undefined;
    }
    catch (error) {
        return messageOf(error);
    }
}
// grep reads its input line by line and matches when any line matches.
function anyLineMatches(pattern, text) {
    const expression = new RegExp(pattern, 'u');
    const lines = text.split('\n');
    if (text.endsWith('\n')) {
        lines.pop();
    }
    return lines.some((line) => expression.test(line));
}
function run() {
    process.exitCode = checkBranch({
        branch: input('branch'),
        types: input('types'),
        exemptPattern: input('exempt-pattern'),
        typesFile: fileURLToPath(commitTypesFile)
    }, actionLog);
}

run();
