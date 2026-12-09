// SCDoc class pages use line-oriented section tags and fenced code examples.
export function helpBlocks(name, source) {
  const page = { title: name, summary: '', description: '', methods: [], arguments: [], warnings: [], examples: [] };
  let argument = null;
  let section = '';
  let example = null;
  let warning = null;
  const plain = (text) => text.replace(/(?:link|code|strong|emphasis)::(.*?)::/gi, '$1');
  for (const line of source.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (example !== null) {
      if (trimmed === '::') {
        page.examples.push(example.join('\n'));
        example = null;
      } else example.push(line);
      continue;
    }
    if (warning !== null) {
      const end = trimmed.endsWith('::');
      warning.push(end ? trimmed.slice(0, -2) : trimmed);
      if (end) {
        page.warnings.push(plain(warning.join('\n').trim()));
        warning = null;
      }
      continue;
    }
    if (/^warning:/i.test(trimmed)) {
      const content = trimmed.replace(/^warning::?\s*/i, '');
      if (/^warning::/i.test(trimmed) && !content.endsWith('::')) warning = [content];
      else page.warnings.push(plain(content.replace(/::$/, '')));
      continue;
    }
    const tag =
      /^(class|title|summary|description|related|categories|method|argument|examples|code|section|subsection|returns|discussion|classmethods|instancemethods)::\s*(.*)$/i.exec(
        trimmed,
      );
    if (tag && !(tag[1].toLowerCase() === 'code' && tag[2].includes('::') && section !== 'examples')) {
      section = tag[1].toLowerCase();
      const value = tag[2];
      argument = null;
      if (section === 'class' || section === 'title') page.title = value || name;
      if (section === 'method')
        page.methods.push(
          ...value
            .split(',')
            .map((s) => s.trim())
            .filter(Boolean),
        );
      if (section === 'argument') {
        argument = { name: value, text: '' };
        page.arguments.push(argument);
      }
      if (section === 'summary' || section === 'description') page[section] = plain(value);
      if (section === 'code') {
        if (value.endsWith('::')) page.examples.push(value.slice(0, -2));
        else example = value ? [value] : [];
      }
      continue;
    }
    if (!trimmed) continue;
    if (argument) argument.text = [argument.text, plain(trimmed)].filter(Boolean).join(' ');
    else if (section === 'summary' || section === 'description')
      page[section] = [page[section], plain(trimmed)].filter(Boolean).join(' ');
  }
  return page;
}
