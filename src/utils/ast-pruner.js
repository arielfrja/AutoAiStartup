/**
 * src/utils/ast-pruner.js
 *
 * AST-Based Code Skeletonizer & Context Pruner
 *
 * Prevents context window bloat by stripping implementation details from
 * source code files while retaining structural signatures (function names,
 * class declarations, exports, comments).
 *
 * Design Pattern: AST Signature Filtering
 * - Parses source files and extracts only structural elements
 * - Replaces function bodies with stubs
 * - Falls back to regex-based extraction when AST libraries unavailable
 *
 * Environment-adaptive: Uses Tree-Sitter if available, regex fallback otherwise.
 */

/**
 * Generate a code skeleton by extracting only structural signatures.
 *
 * Uses regex-based extraction (no native bindings needed):
 * - Function/method declarations
 * - Class declarations
 * - Export statements
 * - Module exports
 * - Comments (single-line and multi-line starts)
 *
 * @param {string} sourceCode - The full source code to skeletonize
 * @returns {string} Skeleton containing only structural elements
 */
function generateCodeSkeleton(sourceCode) {
    if (!sourceCode || typeof sourceCode !== 'string') {
        return '';
    }
    
    const lines = sourceCode.split('\n');
    const skeletonLines = [];
    let inBlockComment = false;
    // Brace-depth aware: `depth` > 0 means we are inside a function/class/
    // control-flow body, where implementation statements must be stripped.
    // `dataMode` marks module-level assignment/object literals
    // (module.exports = { ... }, const CONFIG = { ... }) whose member lines
    // are structural data and must be retained.
    let depth = 0;
    let dataMode = false;

    // Control-flow / statement-opening keywords that must NEVER be treated
    // as method-signature lines inside a body.
    const CONTROL_KEYWORDS = new Set([
        'if', 'for', 'while', 'switch', 'catch', 'try', 'else', 'finally',
        'do', 'return', 'throw', 'new', 'delete', 'typeof', 'void',
        'case', 'default', 'await', 'yield', 'break', 'continue'
    ]);

    const braceDelta = function (s) {
        let o = 0, c = 0;
        for (const ch of s) {
            if (ch === '{') o++;
            else if (ch === '}') c++;
        }
        return o - c;
    };

    // A line that opens a *data* (object-modelled assignment) block rather
    // than a code block. Only meaningful at top level (depth === 0).
    const opensDataBlock = function (t) {
        return /^(module\.exports|exports\.[\w$]+|const\s+\w+|let\s+\w+|var\s+\w+|export\s+(const|let|var)\s+\w+)\s*=\s*\{\s*$/.test(t);
    };

    // Signature lines (function/class/method/arrow) MAY be kept even inside
    // a body: they carry structure. Calls/statements must NOT match.
    const isSignatureLine = function (t) {
        if (/^(export\s+)?(async\s+)?function\b/.test(t)) return true;
        if (/^(export\s+)?class\b/.test(t)) return true;
        if (/^(static\s+)?(async\s+)?constructor\b/.test(t)) return true;
        if (/^(static\s+)?(async\s+)?(get|set)\s+\w+\s*\(/.test(t)) return true;
        // method/arrow signature: `name(args) {` or `name(args) => {`
        const name = (t.match(/^([A-Za-z_$][\w$]*)\s*\(/) || [])[1];
        if (name && !CONTROL_KEYWORDS.has(name) &&
            (t.endsWith('{') || /=>\s*\{?$/.test(t) || t.endsWith('=>'))) {
            return true;
        }
        // arrow with destructured params: `({a}) => {`
        if (/^\([^)]*\)\s*=>\s*\{?$/.test(t)) return true;
        return false;
    };

    for (const line of lines) {
        const trimmed = line.trim();

        // Track block comments
        if (trimmed.startsWith('/*')) {
            inBlockComment = true;
            skeletonLines.push(line);
            if (trimmed.includes('*/')) {
                inBlockComment = false;
            }
            continue;
        }
        if (inBlockComment) {
            skeletonLines.push(line);
            if (trimmed.includes('*/')) {
                inBlockComment = false;
            }
            continue;
        }

        // Comments and blanks are always preserved (blanks only at top level).
        if (trimmed === '') {
            if (depth === 0) skeletonLines.push(line);
            continue;
        }
        if (trimmed.startsWith('//') || trimmed.startsWith('#')) {
            skeletonLines.push(line);
            continue;
        }

        const net = braceDelta(trimmed);

        if (dataMode) {
            // Inside a module-level data/object literal: keep member lines.
            skeletonLines.push(line);
            depth += net;
            if (depth === 0) dataMode = false;
            continue;
        }

        if (depth > 0) {
            // Inside a function/class/control body: keep ONLY structural
            // boundaries (closing brace lines, nested signatures); strip the
            // implementation statements.
            if (trimmed.startsWith('}')) {
                skeletonLines.push(line);
            } else if (isSignatureLine(trimmed)) {
                skeletonLines.push(line);
            }
            depth += net;
            continue;
        }

        // Top level (depth === 0): keep structural elements.
        const isStructural =
            trimmed.startsWith('function ') ||
            trimmed.startsWith('async function ') ||
            trimmed.startsWith('export function ') ||
            trimmed.startsWith('export async function ') ||
            trimmed.startsWith('async ') ||
            trimmed.startsWith('module.exports') ||
            trimmed.startsWith('exports.') ||
            trimmed.startsWith('export ') ||
            trimmed.startsWith('class ') ||
            trimmed.startsWith('export class ') ||
            trimmed.startsWith('export default class ') ||
            trimmed.startsWith('interface ') ||
            trimmed.startsWith('type ') ||
            trimmed.startsWith('const ') ||
            trimmed.startsWith('let ') ||
            trimmed.startsWith('var ') ||
            trimmed.startsWith('import ') ||
            trimmed.startsWith('import(') ||
            trimmed.startsWith('require(') ||
            trimmed.startsWith('/**') ||
            trimmed.startsWith('@') ||
            trimmed.startsWith('constructor');

        if (isStructural) {
            skeletonLines.push(line);
        } else if (trimmed.startsWith('}')) {
            // stray closers at top level balance the structure
            skeletonLines.push(line);
        } else {
            continue;
        }

        depth += net;
        if (net > 0 && opensDataBlock(trimmed)) {
            dataMode = true;
        }
    }

    const skeleton = skeletonLines.join('\n');
    
    // If the skeleton is too large, fall back to first N chars
    if (!skeleton || skeleton.trim().length === 0) {
        // Fallback: just take first 1000 characters
        return sourceCode.slice(0, 1000) + '\n/* ... truncated ... */\n';
    }
    
    return skeleton;
}

/**
 * Estimate the token savings from skeletonization.
 *
 * @param {string} original - Original source code
 * @param {string} skeleton - Skeletonized version
 * @returns {object} - { originalChars, skeletonChars, savingsPercent }
 */
function estimateTokenSavings(original, skeleton) {
    const originalChars = original.length;
    const skeletonChars = skeleton.length;
    const savingsPercent = originalChars > 0
        ? Math.round((1 - skeletonChars / originalChars) * 100)
        : 0;
    
    return { originalChars, skeletonChars, savingsPercent };
}

module.exports = { generateCodeSkeleton, estimateTokenSavings };