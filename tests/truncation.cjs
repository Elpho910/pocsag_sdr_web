const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2] || 'web/index.html', 'utf8');
const start = html.indexOf('<script>') + '<script>'.length;
const end = html.indexOf('// nginx serves an append-only file', start);
assert(start >= '<script>'.length && end > start, 'rendering script not found');
const logEl = { innerHTML: '', querySelectorAll: () => [] };
const document = {
  getElementById: id => id === 'log' ? logEl : {},
  querySelectorAll: () => [],
};
const renderLines = vm.runInNewContext(html.slice(start, end) + '\n;renderLines',
  { document }, { codeGeneration: { strings: false, wasm: false } });

const escape = s => s.replace(/[&<>"']/g, c => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
}[c]));
const line = (alpha, time = '12:00:00', address = '1234567') =>
  `[2027-01-01 ${time}] POCSAG1200: Address: ${address} Function: 3 Alpha: ${alpha}`;
const alpha = (length, prefix = 'ROUTE ONE') => prefix + '//' + 'A'.repeat(length - prefix.length - 2);
const render = lines => { renderLines(lines.join('\n')); return logEl.innerHTML; };
const details = output => [...output.matchAll(/<details\b[^>]*>[\s\S]*?<\/details>/gi)].map(m => m[0]);

test('only 238–240 character alphabetic-ended alpha messages are flagged', () => {
  for (const length of [237, 238, 239, 240, 241]) {
    const original = alpha(length);
    const output = render([line(original)]);
    assert(output.includes(original), `original ${length} must remain visible`);
    assert.equal(output.includes('Possibly truncated'), length >= 238 && length <= 240, `length ${length}`);
    assert.equal(details(output).length, 0);
  }
  const punctuation = alpha(239).slice(0, -1) + '!';
  assert(!render([line(punctuation)]).includes('Possibly truncated'));
});

test('longer copy is escaped in details for either time order, including 90 seconds', () => {
  const original = alpha(239);
  const body = original.split('//')[1];
  const longer = 'OTHER ROUTE//' + body + '<&"\'> extra';
  for (const lines of [
    [line(original, '12:00:00'), line(longer, '12:01:30')],
    [line(longer, '12:00:00'), line(original, '12:01:30')],
  ]) {
    const output = render(lines);
    assert(output.includes('Possibly truncated'));
    assert(output.includes(original), 'original remains visible');
    assert(details(output).some(d => d.includes(escape(longer))), 'details contain escaped verbatim longer copy');
    assert(!output.includes(longer), 'HTML metacharacters are escaped');
  }
});

test('requires a different routing prefix, exact body prefix, six extra characters and a 90 second window', () => {
  const original = alpha(239);
  const body = original.split('//')[1];
  const cases = [
    [original + '123456', '12:00:30'],
    ['OTHER//' + body + '12345', '12:00:30'],
    ['OTHER//' + body.slice(0, -1) + 'B123456', '12:00:30'],
    ['OTHER//' + 'B'.repeat(body.length) + '123456', '12:00:30'],
    ['OTHER//' + body + '123456', '12:01:31'],
  ];
  for (const [candidate, time] of cases) {
    const output = render([line(original), line(candidate, time)]);
    assert(output.includes(original));
    assert.equal(details(output).length, 0, `unexpected match: ${candidate.slice(0, 25)} at ${time}`);
  }
});

test('does not match body prefixes shorter than 30 characters', () => {
  const original = 'R'.repeat(208) + '//' + 'A'.repeat(29);
  assert.equal(original.length, 239);
  const output = render([line(original), line('OTHER//' + 'A'.repeat(29) + '123456', '12:00:30')]);
  assert(output.includes(original));
  assert.equal(details(output).length, 0);
});

test('heartbeats are not flagged or used as longer matches', () => {
  const heartbeatText = 'Northern Paging System 5 Minute Heartbeat';
  const heartbeat = 'ROUTE//' + heartbeatText + 'A'.repeat(239 - 7 - heartbeatText.length);
  const output = render([line(heartbeat, '12:00:00', '1998106')]);
  assert(output.includes(heartbeat));
  assert(!output.includes('Possibly truncated'));
  const original = alpha(239);
  const longerHeartbeat = 'OTHER//' + original.split('//')[1] + heartbeatText;
  assert.equal(details(render([line(original), line(longerHeartbeat, '12:00:30', '1998106')])).length, 0);
});

test('a longer payload can fit in the same total transmitted length and stay open on refresh', () => {
  const original = alpha(240, 'LONG ROUTE');
  const longer = 'R//' + original.split('//')[1] + '123456789';
  assert.equal(longer.length, 240);
  const lines = [line(original), line(longer, '12:00:20', '999999')];
  const first = render(lines);
  assert.equal(details(first).length, 1);
  assert(details(first)[0].includes(lines[1]));
  assert(first.includes(original));
  logEl.querySelectorAll = () => [{dataset:{row:'1'}}];
  try {
    assert.match(details(render([...lines,line('New row')]))[0], /<details[^>]* open>/);
  } finally { logEl.querySelectorAll = () => []; }
});

test('ambiguous endings are withheld, compatible copies show the longest', () => {
  const original = alpha(240);
  const base = 'R//' + original.split('//')[1];
  assert.equal(details(render([line(original),line(base+'111111'),line(base+'222222')])).length,0);
  const result = render([line(original),line(base+'111111'),line(base+'111111222222')]);
  assert(details(result)[0].includes(base+'111111222222'));
  assert(render([line(original.slice(0,-1)+'7')]).includes('Possibly truncated'));
});
