"""Pair independent control-rate BEQs in the pinned Faust straight-line sample loop."""
import re

CALL = re.compile(r'mxNativeBQ\d+\(')
WORD = re.compile(r'\b[A-Za-z_]\w*')
ASSIGN = re.compile(r'\s*(?:(?:float|int) )?(\w+)(?:\[[^]]+\])? = (.+);')
PURE = {'fmaf', 'faust_wrap_sub', 'faust_wrap_add', 'fabs', 'min', 'max'}


def calls(line):
    """Innermost calls first. Controls and clock must be simple, identical operands."""
    for match in reversed(list(CALL.finditer(line))):
        depth = 0
        args = []
        start = match.end()
        for i in range(start, len(line)):
            c = line[i]
            if depth == 0 and c in ',)':
                args.append(line[start:i].strip())
                start = i + 1
                if c == ')':
                    if len(args) == 5 and not CALL.search(args[0]) and all(
                            re.fullmatch(r'[-+.\w]+(?:\[\d+\])?', a) for a in args[1:]):
                        yield match[0][:-1], line[match.start():i+1], args
                    break
            depth += (c == '(') - (c == ')')


def access(line):
    # Graph::runDsp writes to distinct scratch buffers. Treat every array as
    # a single location, including delay lines indexed with different offsets.
    m = ASSIGN.fullmatch(line)
    if not m or re.search(r'&&|\|\||\+\+|--|[;{}]|(?<![=<>!])=(?!=)', m[2]):
        return None
    if any(fn not in PURE and not CALL.fullmatch(fn + '(')
           for fn in re.findall(r'(\w+)\(', m[2])):
        return None
    return m[1], set(WORD.findall(line.split(' = ', 1)[0].partition('[')[2] + ' ' + m[2]))


def lift(lines, i, j):
    # Hoist only prerequisites of the second input. Preserve read-after-write,
    # write-after-read and write-after-write order, or abandon this pair.
    reads, writes = set(access(lines[j])[1]), set()
    before, after = [], []
    for line in reversed(lines[i:j]):
        info = access(line)
        if not info:
            return None
        dst, src = info
        if dst in reads or dst in writes or src & writes:
            before.append(line)
            reads.update(src)
            writes.add(dst)
        else:
            after.append(line)
    if not after or after[-1] != lines[i]:
        return None
    return before[::-1], after[::-1]


def pair(code, sections):
    head, sep, body = code.partition('for (int i0 = 0; i0 < count;')
    loop, end, tail = body.partition('\n\t\t}')
    if not sep or not end or '{' in loop.split('\n', 1)[-1] or 'mxPair' in code:
        return code, {}
    lines = loop.splitlines()
    paired = {}
    while True:
        candidates = {}
        for j, line in enumerate(lines):
            if "auto mxPair" in line or not CALL.search(line) or '?' in line or not access(line):
                continue
            for field, expr, args in calls(line):
                kind = sections.get(field)
                if not kind or kind == 'Sos':
                    continue
                key = (kind, *args[1:])
                if key in candidates:
                    i, other, old, left = candidates[key]
                    if i < j and (plan := lift(lines, i, j)):
                        before, after = plan
                        var = 'mxPair' + str(len(paired))
                        inputs = ', '.join([left, *args])
                        after[0] = after[0].replace(old, var + '.left')
                        lines[j] = line.replace(expr, var + '.right')
                        lines[i:j] = before + [f'\t\t\tauto {var} = {other}({inputs});'] + after
                        paired[other] = field
                        break
                candidates[key] = (j, field, expr, args[0])
            else:
                continue
            break
        else:
            return head + sep + '\n'.join(lines) + end + tail, paired
