const metadata = ['name', 'description', 'url']
const practices = [
  'id',
  'ru',
  'en',
  'timed',
  'supportsTicks',
  'ticksByDefault',
  'source',
  'coefficient',
  'unitLabel',
]
const steps = ['parentId', 'practiceId', 'seconds']

function table(fields, records) {
  return {
    fields,
    rows: records.map((row) => fields.map((field) => row[field])),
  }
}
function records({ fields, rows }) {
  return rows.map((row) =>
    Object.fromEntries(fields.map((field, i) => [field, row[i]])),
  )
}

export function pack(doc) {
  const rows = doc.practices.flatMap((p) =>
    p.steps.map((s) => ({ ...s, tickSeconds: s.tickSeconds ?? null, parentId: p.id })),
  )
  const timed = rows.some((s) => s.tickSeconds != null)
  return {
    version: timed ? 2 : 1,
    set: table(metadata, [doc]),
    practices: table(practices, doc.practices),
    steps: table(timed ? [...steps, 'tickSeconds'] : steps, rows),
  }
}

export function unpack(data) {
  const members = records(data.practices).map((p) => ({ ...p, steps: [] }))
  const index = new Map(members.map((p) => [p.id, p]))
  for (const { parentId, ...step } of records(data.steps))
    index.get(parentId).steps.push(step)
  return { ...records(data.set)[0], version: data.version, practices: members }
}
