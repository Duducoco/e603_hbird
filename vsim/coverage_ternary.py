"""Locate coverage points for ternary expressions in the original RTL."""
from bisect import bisect_right
from collections import defaultdict
from functools import lru_cache
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parents[1]
INSTALL = ROOT / 'tools/slang-install'
GENERATED_SELECT = re.compile(r'([\w$.]+)\[(\d+)\]')
GENERATE_VALUE = re.compile(r'([a-zA-Z_$][\w$]*)=(\d+)')
GEN_INDEX = re.compile(r'([a-zA-Z_$][\w$]*)=(-?\d+)')
INDEXED_BLOCK = re.compile(r'[a-zA-Z_$][\w$]*\[-?\d+\]')
ARITHMETIC_SELECT = re.compile(r'\[([0-9_\s()+*/%-]*[+*/%-][0-9_\s()+*/%-]*)\]')
SIZED_GENERATE_SELECT = re.compile(
    r'(?<![\w$\'])((?:[a-zA-Z_$][\w$]*|\d{1,10}))'
    r'\[\s*\(\s*([a-zA-Z_$][\w$]*|\d{1,2})\s*-\s*1\s*\)\s*:\s*0\s*\]')
REPEATED_BIT = re.compile(r"\{\s*\(?\s*([a-zA-Z_$][\w$]*|\d{1,2})\s*\)?\s*\{\s*1'[bBdDhHoO]([01])\s*\}\s*\}")
SOURCE_PARAMETER_SLICE = re.compile(r'\[(?:\(\s*)?([a-zA-Z_$][\w$]*)\s*-\s*1\s*(?:\)\s*)?:\s*0\s*\]')
NAMED_BIT_SELECT = re.compile(r'\[[a-zA-Z_$][\w$]*\]')
INTEGER_ZERO = re.compile(r"(?:[1-9][\d_]*'s?[bodh])?0[0_]*", re.IGNORECASE)
SIZED_INTEGER = re.compile(r"([1-9]\d*)'(s?)([bodh])([0-9a-f]+)", re.IGNORECASE)
if INSTALL.is_dir():
    sys.path.insert(0, str(INSTALL))
try:
    from pyslang import syntax
except ModuleNotFoundError as error:
    if error.name != 'pyslang':
        raise
    syntax = None


def unparenthesized(node):
    while isinstance(node, syntax.ParenthesizedExpressionSyntax):
        node = node.expression
    return node


def equality_operand(node, other):
    node, other = unparenthesized(node), unparenthesized(other)
    # VCS can spell a plain signal comparison to zero with the signal width.
    # Restrict the normalization to reads whose value is independent of context width.
    if (isinstance(other, (syntax.IdentifierNameSyntax, syntax.IdentifierSelectNameSyntax))
            and isinstance(node, (syntax.LiteralExpressionSyntax, syntax.IntegerVectorExpressionSyntax))
            and INTEGER_ZERO.fullmatch(''.join(token.rawText for token in node))):
        return None
    return node


def constant_index(node, substitutions):
    node = unparenthesized(node)
    if isinstance(node, syntax.IdentifierNameSyntax):
        value = substitutions.get(node.identifier.rawText)
    elif isinstance(node, syntax.LiteralExpressionSyntax):
        text = ''.join(token.rawText for token in node).replace('_', '')
        value = int(text) if text.isdecimal() and len(text) <= 10 else None
    elif isinstance(node, syntax.BinaryExpressionSyntax):
        left = constant_index(node.left, substitutions)
        right = constant_index(node.right, substitutions)
        if left is None or right is None:
            return None
        operator = node.operatorToken.rawText
        if operator == '+':
            value = left + right
        elif operator == '-':
            value = left - right
        elif operator == '*':
            value = left * right
        elif operator == '%' and right:
            value = left % right
        elif operator == '/' and right:
            value = left // right
        else:
            return None
    else:
        return None
    # Restrict normalization to calculations with unambiguous 32-bit results.
    return value if value is not None and 0 <= value < (1 << 31) else None


@lru_cache(maxsize=8192)
def decimal_index(text):
    tree = syntax.SyntaxTree.fromText(f'module probe; wire [31:0] value = {text}; endmodule')
    initializers = []
    tree.root.visit(lambda node: initializers.append(node.expr)
                    if isinstance(node, syntax.EqualsValueClauseSyntax) else None)
    if len(initializers) == 1 and not tree.diagnostics:
        return constant_index(initializers[0], {})
    return None


def structure(node, index_values=None, flatten_bitwise=False):
    """Compare syntax while retaining operator precedence."""
    key, pending = [], [node]
    # Generated RTL can contain hundreds of left-associated operators. Include
    # the child count in the flat key to preserve the tree without recursion.
    while pending:
        current = unparenthesized(pending.pop())
        if current is None:
            key.append(('integer_zero',))
        elif isinstance(current, syntax.SyntaxNode):
            if index_values is not None and isinstance(current, syntax.BitSelectSyntax):
                value = constant_index(current.expr, index_values)
                if value is not None:
                    key.append(('constant_bit_select', value))
                    continue
            if isinstance(current, syntax.LiteralExpressionSyntax):
                digits = ''.join(token.rawText for token in current).replace('_', '')
                if re.fullmatch(r'[0-9]+', digits):
                    key.append(('unsized_decimal_integer', digits.lstrip('0') or '0'))
                    continue
            if isinstance(current, syntax.IntegerVectorExpressionSyntax):
                number = SIZED_INTEGER.fullmatch(''.join(token.rawText for token in current).replace('_', ''))
                if number is not None:
                    width, signed, base, digits = number.groups()
                    radix = {'b': 2, 'o': 8, 'd': 10, 'h': 16}[base.lower()]
                    try:
                        key.append(('sized_integer', int(width), bool(signed), int(digits, radix)))
                        continue
                    except ValueError:
                        pass
            operator = (current.operatorToken.rawText
                        if isinstance(current, syntax.BinaryExpressionSyntax) else None)
            if flatten_bitwise and operator in ('&', '|'):
                operands, group = [], [current]
                while group:
                    operand = unparenthesized(group.pop())
                    if (isinstance(operand, syntax.BinaryExpressionSyntax)
                            and operand.operatorToken.rawText == operator):
                        group.extend((operand.right, operand.left))
                    else:
                        operands.append(operand)
                key.append(('associative_bitwise', operator, len(operands)))
                pending.extend(reversed(operands))
                continue
            if operator in ('==', '!='):
                children = (equality_operand(current.left, current.right),
                            equality_operand(current.right, current.left))
            else:
                children = list(current)
            key.append((current.kind, len(children)))
            pending.extend(reversed(children))
        else:
            key.append((current.kind, current.rawText))
    return tuple(key)


@lru_cache(None)
def predicate_structure(text, index_values=None, flatten_bitwise=False):
    tree = syntax.SyntaxTree.fromText(f'module probe; wire value = ({text}) ? 1 : 0; endmodule')
    predicates = []
    tree.root.visit(lambda node: predicates.append(node.predicate)
                    if isinstance(node, syntax.ConditionalExpressionSyntax) else None)
    substitutions = dict(index_values) if index_values is not None else None
    return (structure(predicates[0], substitutions, flatten_bitwise)
            if predicates and not len(tree.diagnostics) else None)


def enclosing_instantiation(node):
    parent = node.parent
    while isinstance(parent, (syntax.SimpleSequenceExprSyntax, syntax.SimplePropertyExprSyntax,
                              syntax.PortConnectionSyntax, syntax.HierarchicalInstanceSyntax)):
        parent = parent.parent
    return parent if isinstance(parent, syntax.HierarchyInstantiationSyntax) else None


def ternary_then_offset(node):
    arm = unparenthesized(node.left)
    if isinstance(arm, syntax.ConditionalExpressionSyntax):
        return arm.question.location.offset
    if isinstance(arm, syntax.BinaryExpressionSyntax):
        return arm.operatorToken.location.offset
    if isinstance(arm, syntax.MultipleConcatenationExpressionSyntax):
        return arm.concatenation.openBrace.location.offset
    if (isinstance(arm, syntax.IdentifierSelectNameSyntax) and len(arm.selectors)
            and isinstance(arm.selectors[-1], syntax.ElementSelectSyntax)):
        return arm.selectors[-1].openBracket.location.offset
    return arm.sourceRange.start.offset


@lru_cache(None)
def ternaries(filename):
    try:
        source = (ROOT / filename).read_bytes()
    except OSError:
        return {}, {}, {}, (), ({}, set(), {}, {}), {}
    starts = [0, *(match.end() for match in re.finditer(rb'\n', source))]
    by_predicate = defaultdict(list)
    by_line = defaultdict(set)
    generated_selects = defaultdict(list)
    generate_blocks = []
    boolean_expressions = defaultdict(list)
    boolean_lines = set()
    generated_boolean = defaultdict(list)
    parameter_expressions = defaultdict(list)
    generated_predicates = defaultdict(list)

    def location(offset):
        line = bisect_right(starts, offset)
        return line, offset - starts[line - 1] + 1

    def visit(node):
        if isinstance(node, syntax.GenerateBlockSyntax) and node.beginName:
            first = bisect_right(starts, node.sourceRange.start.offset)
            last = bisect_right(starts, node.sourceRange.end.offset)
            block_names = [node.beginName.name.rawText]
            parent = node.parent
            while parent is not None:
                if isinstance(parent, syntax.GenerateBlockSyntax) and parent.beginName:
                    block_names.append(parent.beginName.name.rawText)
                parent = parent.parent
            generate_blocks.append((first, last, tuple(reversed(block_names))))
        if isinstance(node, syntax.BinaryExpressionSyntax) and node.operatorToken.rawText in (
                '&', '&&', '|', '||', '^', '==', '!='):
            operator = node.operatorToken.rawText
            if operator in ('==', '!='):
                text = str(node)
                if SOURCE_PARAMETER_SLICE.search(text) or REPEATED_BIT.search(text):
                    position = node.operatorToken.location.offset
                    line = bisect_right(starts, position)
                    column = position - starts[line - 1] + 1
                    normalized = SOURCE_PARAMETER_SLICE.sub(r'[\1-1:0]', text)
                    enclosing = node
                    while isinstance(enclosing.parent, syntax.ExpressionSyntax):
                        enclosing = enclosing.parent
                    parent = enclosing.parent
                    if isinstance(parent, syntax.EqualsValueClauseSyntax):
                        parent = parent.parent
                    first = (bisect_right(starts, parent.sourceRange.start.offset)
                             if isinstance(parent, (syntax.ContinuousAssignSyntax, syntax.DeclaratorSyntax))
                             else line)
                    for vcs_line in range(first, line + 1):
                        parameter_expressions[vcs_line, compact_comparison(normalized)].append((line, column))
            elif operator == '^':
                text = compact_comparison(str(node))
                if NAMED_BIT_SELECT.search(text):
                    position = node.operatorToken.location.offset
                    line = bisect_right(starts, position)
                    column = position - starts[line - 1] + 1
                    parameter_expressions[line, text].append((line, column))
            enclosing = node
            while isinstance(enclosing.parent, syntax.ParenthesizedExpressionSyntax):
                enclosing = enclosing.parent
            parent = enclosing.parent
            boolean_operators = ('&', '|', '&&', '||')
            # Exact instrumentation also observes mixed Boolean subexpressions
            # in continuous assignments, at their own operator locations.
            if ((isinstance(parent, syntax.BinaryExpressionSyntax)
                 and parent.operatorToken.rawText in boolean_operators
                 and parent.operatorToken.rawText != node.operatorToken.rawText)
                    or (node.operatorToken.rawText == '^' and isinstance(parent, syntax.PrefixUnaryExpressionSyntax)
                        and parent.operatorToken.rawText == '!')):
                while (isinstance(enclosing.parent, syntax.ParenthesizedExpressionSyntax)
                       or isinstance(enclosing.parent, syntax.PrefixUnaryExpressionSyntax)
                       and enclosing.parent.operatorToken.rawText == '!'
                       or isinstance(enclosing.parent, syntax.BinaryExpressionSyntax)
                       and enclosing.parent.operatorToken.rawText in boolean_operators):
                    enclosing = enclosing.parent
                parent = enclosing.parent
            statement = enclosing_instantiation(enclosing)
            if isinstance(parent, syntax.EqualsValueClauseSyntax):
                statement = parent.parent
            elif isinstance(parent, syntax.BinaryExpressionSyntax) and parent.operatorToken.rawText in ('=', '<='):
                if parent.right == enclosing and isinstance(parent.parent, (syntax.ContinuousAssignSyntax,
                                                                           syntax.ExpressionStatementSyntax)):
                    statement = parent.parent
            if statement is not None:
                position = node.operatorToken.location.offset
                line = bisect_right(starts, position)
                first = bisect_right(starts, statement.sourceRange.start.offset)
                if first <= line:
                    column = position - starts[line - 1] + 1
                    for flatten_bitwise in (False, True):
                        key = structure(node, flatten_bitwise=flatten_bitwise)
                        boolean_expressions[flatten_bitwise, key].append((first, line, column))
                    boolean_lines.update(range(first, line + 1))
                    if any(isinstance(parent, syntax.LoopGenerateSyntax)
                           for parent in parents(node)):
                        template = str(node)
                        for vcs_line in range(first, line + 1):
                            generated_boolean[vcs_line].append((template, line, column))
        if not isinstance(node, syntax.ConditionalExpressionSyntax):
            return
        line, column = location(ternary_then_offset(node))
        child = node
        while isinstance(child.parent, syntax.ParenthesizedExpressionSyntax):
            child = child.parent
        parent = child.parent
        parent_arm = None
        if isinstance(parent, syntax.ConditionalExpressionSyntax):
            if child == parent.left or child == parent.right:
                parent_arm = (*location(ternary_then_offset(parent)), child == parent.left)
        enclosing = node
        while isinstance(enclosing.parent, syntax.ExpressionSyntax):
            enclosing = enclosing.parent
        first = bisect_right(starts, enclosing.sourceRange.start.offset)
        last = bisect_right(starts, node.question.location.offset)
        # VCS reports a pin expression at the beginning of the instantiation.
        instantiation = enclosing_instantiation(enclosing)
        if instantiation is not None:
            first = bisect_right(starts, instantiation.sourceRange.start.offset)
        elif isinstance(enclosing.parent, syntax.EqualsValueClauseSyntax):
            declarator = enclosing.parent.parent
            first = bisect_right(starts, declarator.sourceRange.start.offset)
        scopes = []
        parent = node.parent
        while parent is not None:
            if isinstance(parent, syntax.GenerateBlockSyntax) and parent.beginName:
                scopes.append(parent.beginName.name.rawText)
            parent = parent.parent
        scope = tuple(reversed(scopes))
        by_predicate[structure(node.predicate)].append((first, last, line, column, scope, parent_arm))
        if scope:
            for number in range(first, last + 1):
                by_line[number].add(scope)
                generated_predicates[number].append((str(node.predicate), line, column, scope))
        assignment = node.parent
        if (not isinstance(assignment, syntax.BinaryExpressionSyntax)
                or assignment.operatorToken.rawText != '='
                or not isinstance(assignment.parent, syntax.ContinuousAssignSyntax)
                or len(node.predicate.conditions) != 1):
            return
        select = node.predicate.conditions[0].expr
        if (not isinstance(select, syntax.IdentifierSelectNameSyntax)
                or len(select.selectors) != 1):
            return
        element = select.selectors[0]
        if (not isinstance(element, syntax.ElementSelectSyntax)
                or not isinstance(element.selector, syntax.BitSelectSyntax)
                or not isinstance(element.selector.expr, syntax.IdentifierNameSyntax)):
            return
        index = element.selector.expr.identifier.rawText
        parent = assignment.parent
        while parent is not None:
            if isinstance(parent, syntax.LoopGenerateSyntax) and parent.identifier.rawText == index:
                position = element.openBracket.location.offset
                select_line = bisect_right(starts, position)
                select_col = position - starts[select_line - 1] + 1
                name = select.identifier.rawText
                for number in range(first, last + 1):
                    generated_selects[number, name, index].append((scope, select_line, select_col))
                break
            parent = parent.parent

    syntax.SyntaxTree.fromText(source.decode()).root.visit(visit)
    return (by_predicate, by_line, generated_selects, tuple(generate_blocks),
            (boolean_expressions, boolean_lines, generated_boolean, parameter_expressions), generated_predicates)


def parents(node):
    while node.parent is not None:
        node = node.parent
        yield node


def without_generate_scope(predicate, scope, indexed_scope=()):
    # Match only qualification from the source's enclosing generate blocks.
    indexed_names = {part.partition('[')[0]: part for part in indexed_scope}
    for length in range(len(scope), 0, -1):
        prefix = []
        for name in scope[:length]:
            indexed = indexed_names.get(name)
            prefix.append('(?:' + re.escape(name) + '|' + re.escape(indexed) + ')'
                          if indexed is not None else re.escape(name))
        predicate = re.sub(r'(?<![\w$.])' + r'\.'.join(prefix) + r'\.', '', predicate)
    return predicate


@lru_cache(None)
def ternary_anchor(filename, vcs_line, predicate, parent_arm=None):
    if syntax is None:
        return None
    by_predicate, by_line, _, _, _, _ = ternaries(filename)
    expected = predicate_structure(predicate)
    candidates = {(line, column, parent) for first, last, line, column, _, parent in by_predicate.get(expected, ())
                  if first <= vcs_line <= last}
    for scope in by_line.get(vcs_line, ()):
        unqualified = without_generate_scope(predicate, scope)
        if unqualified == predicate:
            continue
        expected = predicate_structure(unqualified)
        candidates.update((line, column, parent)
                          for first, last, line, column, actual, parent in by_predicate.get(expected, ())
                          if actual == scope and first <= vcs_line <= last)
    locations = {(line, column) for line, column, parent in candidates
                 if parent_arm is None or parent_arm == parent}
    return next(iter(locations)) if len(locations) == 1 else None


@lru_cache(None)
def boolean_expression_anchor(filename, vcs_line, expression, scope=(), *, flatten_bitwise=False):
    if syntax is None:
        return None
    _, _, _, _, (expressions, lines, generated, _), _ = ternaries(filename)
    if vcs_line not in lines:
        return None
    tree = syntax.SyntaxTree.fromText(f'module probe; wire value = {expression}; endmodule')
    clauses = []
    tree.root.visit(lambda node: clauses.append(node.expr)
                    if isinstance(node, syntax.EqualsValueClauseSyntax) else None)
    if len(clauses) != 1 or len(tree.diagnostics):
        return None
    if not scope:
        key = structure(clauses[0], flatten_bitwise=flatten_bitwise)
        candidates = {(line, column) for first, line, column in expressions.get((flatten_bitwise, key), ())
                      if first <= vcs_line <= line}
    else:
        substitutions = {block.partition('[')[0]: int(block.partition('[')[2][:-1])
                         for block in scope if INDEXED_BLOCK.fullmatch(block)}
        loops = [loop for loop in generate_loops(filename) if loop[0] <= vcs_line <= loop[1]]
        if (len(substitutions) != len(scope) or len(loops) != len(scope)
                or tuple(block for _, _, _, block in loops) != tuple(substitutions)):
            return None
        values = tuple((variable, substitutions[block]) for _, _, variable, block in loops)
        expected = predicate_structure(expression, (), flatten_bitwise)
        if expected is None:
            return None
        candidates = {(line, column) for template, line, column in generated.get(vcs_line, ())
                      if predicate_structure(template, values, flatten_bitwise) == expected}
    return next(iter(candidates)) if len(candidates) == 1 else None


def compact_comparison(expression):
    return re.sub(r'[()\s]', '', expression)


@lru_cache(None)
def parameter_expression_anchor(filename, line, expression):
    if syntax is None:
        return None
    _, _, _, _, (_, _, _, expressions), _ = ternaries(filename)
    locations = expressions.get((line, compact_comparison(expression)), ())
    return locations[0] if len(locations) == 1 else None


@lru_cache(None)
def generated_select_anchor(filename, vcs_line, predicate, generate_info):
    if syntax is None:
        return None
    select = GENERATED_SELECT.fullmatch(predicate)
    generated = GENERATE_VALUE.fullmatch(generate_info)
    if not select or not generated or select[2] != generated[2]:
        return None
    qualifier, _, signal = select[1].rpartition('.')
    _, _, generated_selects, _, _, _ = ternaries(filename)
    candidates = [(line, column, f'{signal}[{select[2]}]') for scope, line, column in
                  generated_selects.get((vcs_line, signal, generated[1]), ()) if not qualifier
                  or any(qualifier == '.'.join(scope[:depth]) for depth in range(1, len(scope) + 1))]
    return candidates[0] if len(candidates) == 1 else None


@lru_cache(None)
def local_generate_expression(filename, line, expression, scope=(), parameters=(), *, normalize_constants=True):
    if syntax is None:
        return expression
    if scope and not scope[0].startswith('unresolved:'):
        def normalize(match):
            value = decimal_index(match[1])
            return match[0] if value is None else f'[{value}]'

        expression = ARITHMETIC_SELECT.sub(normalize, expression)
    if normalize_constants and (SIZED_GENERATE_SELECT.search(expression) or REPEATED_BIT.search(expression)):
        constants = {**module_localparams(filename, line), **dict(parameters)}
        generated = {int(block.partition('[')[2][:-1]) for block in scope
                     if INDEXED_BLOCK.fullmatch(block)}

        def normalize_range(match):
            operand, bound = match.groups()
            width = int(bound) if bound.isdecimal() else constants.get(bound)
            if width is None or not 1 <= width <= 32:
                return match[0]
            if operand.isdecimal():
                value = int(operand)
                if value not in generated or value >= 1 << 31:
                    return match[0]
                return f"{width}'d{value & ((1 << width) - 1)}"
            return f'{operand}[{width - 1}:0]' if width > 1 else f'{operand}[0]'

        def normalize_repetition(match):
            bound, bit = match.groups()
            width = int(bound) if bound.isdecimal() else constants.get(bound)
            if width is None and bit == '0':
                # Every legal repetition width produces unsigned zero.
                return "1'd0"
            if width is None or not 1 <= width <= 64:
                return match[0]
            return f"{width}'d{((1 << width) - 1) if bit == '1' else 0}"

        expression = SIZED_GENERATE_SELECT.sub(normalize_range, expression)
        expression = REPEATED_BIT.sub(normalize_repetition, expression)
    if '.' not in expression:
        return expression
    _, _, _, blocks, _, _ = ternaries(filename)
    scopes = {scope for first, last, scope in blocks if first <= line <= last}
    if not scopes:
        return expression
    depth = max(map(len, scopes))
    deepest = [scope for scope in scopes if len(scope) == depth]
    if len(deepest) != 1:
        return expression
    return without_generate_scope(expression, deepest[0], scope)


@lru_cache(None)
def module_localparam_ranges(filename):
    """Index simple module-scope localparams whose names cannot be shadowed."""
    try:
        source = (ROOT / filename).read_bytes()
    except OSError:
        return ()
    starts = [0, *(match.end() for match in re.finditer(rb'\n', source))]
    ranges = []

    def record(node):
        if not isinstance(node, syntax.ModuleDeclarationSyntax):
            return
        constants = {}
        declared = defaultdict(int)

        def count(child):
            if isinstance(child, syntax.DeclaratorSyntax):
                declared[child.name.rawText] += 1
            elif isinstance(child, syntax.GenvarDeclarationSyntax):
                for name in child.identifiers:
                    if isinstance(name, syntax.IdentifierNameSyntax):
                        declared[name.identifier.rawText] += 1
            elif isinstance(child, syntax.LoopGenerateSyntax):
                declared[child.identifier.rawText] += 1

        node.visit(count)
        for member in node.members:
            if not isinstance(member, syntax.ParameterDeclarationStatementSyntax):
                continue
            declaration = member.parameter
            if (not isinstance(declaration, syntax.ParameterDeclarationSyntax)
                    or declaration.keyword.rawText != 'localparam'
                    or not isinstance(declaration.type, syntax.ImplicitTypeSyntax)
                    or declaration.type.signing.rawText or len(declaration.type.dimensions)):
                continue
            for item in declaration.declarators:
                if not isinstance(item, syntax.DeclaratorSyntax) or not item.initializer or len(item.dimensions):
                    continue
                name = item.name.rawText
                value = constant_index(item.initializer.expr, {})
                if declared[name] == 1 and value is not None and 1 <= value <= 32:
                    constants[name] = value
        if constants:
            ranges.append((bisect_right(starts, node.sourceRange.start.offset),
                           bisect_right(starts, node.sourceRange.end.offset), constants))

    syntax.SyntaxTree.fromText(source.decode()).root.visit(record)
    return tuple(ranges)


@lru_cache(None)
def module_localparams(filename, line):
    candidates = [values for first, last, values in module_localparam_ranges(filename) if first <= line <= last]
    return candidates[0] if len(candidates) == 1 else {}


@lru_cache(None)
def generate_loops(filename):
    if syntax is None:
        return ()
    try:
        source = (ROOT / filename).read_bytes()
    except OSError:
        return ()
    starts = [0, *(match.end() for match in re.finditer(rb'\n', source))]
    loops = []

    def record(node):
        if (isinstance(node, syntax.LoopGenerateSyntax)
                and isinstance(node.block, syntax.GenerateBlockSyntax) and node.block.beginName):
            first = bisect_right(starts, node.block.sourceRange.start.offset)
            last = bisect_right(starts, node.block.sourceRange.end.offset - 1)
            loops.append((first, last, node.identifier.rawText, node.block.beginName.name.rawText))

    syntax.SyntaxTree.fromText(source.decode()).root.visit(record)
    return tuple(loops)


def vcs_generate_scope(locations, generate_info):
    if not generate_info:
        return ()
    fields = generate_info.split(',')
    values = dict(match.groups() for field in fields if (match := GEN_INDEX.fullmatch(field.strip())))
    if len(fields) == len(values) and len({file for file, _ in locations}) == 1:
        file = locations[0][0]
        lines = [line for _, line in locations]
        loops = [loop for loop in generate_loops(file) if loop[0] <= min(lines) and max(lines) <= loop[1]]
        if len(loops) == len(values) and {variable for _, _, variable, _ in loops} == values.keys():
            # The syntax visit records containing loops before their children.
            return tuple(f'{block}[{int(values[variable])}]' for _, _, variable, block in loops)
    return ('unresolved:' + generate_info,)


@lru_cache(None)
def scoped_select_anchor(filename, line, select, generate_info):
    variable = generate_info.partition('=')[0]
    predicate = f'{select.partition("[")[0]}[{variable}]'
    anchor = ternary_anchor(filename, line, predicate)
    scope = vcs_generate_scope(((filename, line),), generate_info)
    if anchor is not None and scope and not scope[0].startswith('unresolved:'):
        return (*anchor, scope)
    return None


@lru_cache(None)
def generated_ternary_anchor(filename, vcs_line, predicate, generate_info):
    if syntax is None:
        return None
    scope = vcs_generate_scope(((filename, vcs_line),), generate_info)
    if not scope or scope[0].startswith('unresolved:'):
        return None
    substitutions = tuple((name, int(value)) for name, value in
                          (field.strip().split('=', 1) for field in generate_info.split(',')))
    _, _, _, _, _, predicates = ternaries(filename)
    candidates = set()
    for template, line, column, named_scope in predicates.get(vcs_line, ()):
        if vcs_generate_scope(((filename, line),), generate_info) != scope:
            continue
        expected = predicate_structure(without_generate_scope(predicate, named_scope, scope), ())
        if expected is not None and predicate_structure(template, substitutions) == expected:
            candidates.add((line, column, scope))
    if not candidates:
        select = generated_select_anchor(filename, vcs_line, predicate, generate_info)
        if select is not None:
            return scoped_select_anchor(filename, vcs_line, select[2], generate_info)
    return next(iter(candidates)) if len(candidates) == 1 else None


def verilator_generate_label(label):
    base, marker, hierarchy = label.partition(' @gen=')
    if not marker:
        return base, ()
    return base, tuple(part for part in hierarchy.split('.') if INDEXED_BLOCK.fullmatch(part))
