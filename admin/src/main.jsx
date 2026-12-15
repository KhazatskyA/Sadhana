import React, { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import {
  Check,
  Copy,
  Globe2,
  KeyRound,
  Layers,
  Leaf,
  LockKeyhole,
  LogOut,
  Pencil,
  Plus,
  RefreshCw,
  Search,
  Share2,
  Smartphone,
  Timer,
  Trash2,
} from 'lucide-react'
import { Arrows, Dialog, metrics, PracticeEditor } from './Practice'
import { pack, unpack } from './transport'
import './style.css'

async function api(path, method = 'GET', data) {
  const headers = { 'X-Admin': '1', 'Content-Type': 'application/json' }
  let body = JSON.stringify(data)
  if (
    body &&
    path.startsWith('sets') &&
    method !== 'DELETE' &&
    typeof CompressionStream !== 'undefined'
  ) {
    headers['Content-Encoding'] = 'gzip'
    body = await new Response(
      new Blob([body]).stream().pipeThrough(new CompressionStream('gzip')),
    ).arrayBuffer()
  }
  const response = await fetch('/api/admin/' + path, { method, headers, body })
  if (!response.ok) {
    const message = {
      401: path === 'login' ? 'Проверьте логин и пароль.' : 'Войдите снова.',
      404: 'Набор не найден или нет доступа. Проверьте UID.',
      409: 'Набор уже изменён. Скопируйте нужные правки и обновите список.',
      413: 'Набор превышает 512 КБ.',
      422: 'Проверьте название, адрес страницы, показатели и этапы.',
      429: 'Слишком много запросов. Попробуйте через минуту.',
    }[response.status]
    throw Object.assign(
      new Error(message || 'Ошибка сервера. Повторите попытку.'),
      { status: response.status },
    )
  }
  const result = await response.json()
  if (result.document) result.document = unpack(result.document)
  return result
}

function Brand() {
  return (
    <div className="brand">
      <span>
        <Leaf />
      </span>
      Sadhana
    </div>
  )
}

function Codes({ entry, close }) {
  const [copied, mark] = useState('')
  function code(label, secret, hint) {
    return (
      <div className="stack compact">
        <label>
          {label}
          <div className="line">
            <input readOnly value={secret} onFocus={(e) => e.target.select()} />
            <button
              title={'Копировать ' + label}
              onClick={async () => {
                try {
                  await navigator.clipboard.writeText(secret)
                  mark(secret)
                } catch {
                  mark('error')
                }
              }}
            >
              {copied === secret ? <Check /> : <Copy />}
            </button>
          </div>
        </label>
        <small>{hint}</small>
      </div>
    )
  }
  return (
    <Dialog title="Доступ к набору" close={close}>
      <div className="stack">
        {code(
          'UID для загрузки',
          entry.uid,
          entry.mobile
            ? 'Этот код даёт доступ на телефоне и право на редактирование в админке.'
            : 'Для приложения на телефоне. Получатель скачает отдельную копию.',
        )}
        {code(
          'Админский UID',
          entry.adminUid,
          'Только для администраторов. Получатель сможет редактировать, публиковать, передавать и удалять набор.',
        )}
        {copied === 'error' && (
          <p role="alert">Выделите код и скопируйте вручную.</p>
        )}
      </div>
    </Dialog>
  )
}

const empty = () => ({
  document: { version: 1, name: '', description: '', url: '', practices: [] },
  public: false,
})

function App() {
  const [account, accountSet] = useState()
  const [entry, select] = useState(null)
  const [dirty, mark] = useState(false)
  const [busy, wait] = useState(false)
  const [error, fail] = useState('')
  const [search, filter] = useState('')
  const [dialog, show] = useState(null)
  const doc = entry?.document
  const items = doc?.practices
  const discard = () => !dirty || confirm('Выйти без сохранения изменений?')
  function open(next) {
    select(next)
    mark(false)
    fail('')
    show(null)
    window.scrollTo(0, 0)
  }
  function change(patch) {
    select({ ...entry, document: { ...doc, ...patch } })
    mark(true)
    fail('')
  }
  async function run(action) {
    if (busy) return
    wait(true)
    fail('')
    try {
      await action()
    } catch (e) {
      if (e.status === 401 && account) {
        accountSet(null)
        show(null)
      }
      fail(
        e instanceof TypeError
          ? 'Сервер недоступен. Проверьте соединение.'
          : e.message,
      )
    } finally {
      wait(false)
    }
  }
  async function reload(id) {
    const list = await api('sets')
    const selected = id ?? list.sets[0]?.id
    const next = selected ? await api('sets/' + selected) : null
    accountSet(list)
    filter('')
    open(next)
  }
  useEffect(() => {
    run(async () => {
      try {
        await reload()
      } catch (e) {
        accountSet(null)
        if (e.status !== 401) throw e
      }
    })
  }, [])
  useEffect(() => {
    if (!dirty) return
    const warn = (e) => {
      e.preventDefault()
      e.returnValue = true
    }
    window.addEventListener('beforeunload', warn)
    return () => window.removeEventListener('beforeunload', warn)
  }, [dirty])

  if (account === undefined) return <main>Загрузка…</main>
  if (!account)
    return (
      <div className="login">
        <form
          className="stack card"
          onSubmit={(e) => {
            e.preventDefault()
            const fields = Object.fromEntries(new FormData(e.target))
            run(async () => {
              await api('login', 'POST', fields)
              await reload()
            })
          }}
        >
          <Brand />
          <h1>Вход в редактор</h1>
          <label>
            Логин
            <input name="login" autoFocus autoComplete="username" required />
          </label>
          <label>
            Пароль
            <input
              name="password"
              type="password"
              autoComplete="current-password"
              required
            />
          </label>
          {error && <p role="alert">{error}</p>}
          <button className="primary" disabled={busy}>
            Войти
          </button>
        </form>
      </div>
    )

  function save(e) {
    e.preventDefault()
    if (!doc.name.trim()) return fail('Укажите название набора.')
    const document = pack({
      ...doc,
      name: doc.name.trim(),
      url: doc.url.trim(),
    })
    run(async () => {
      const result = entry.id
        ? await api('sets/' + entry.id, 'PUT', {
            document,
            revision: entry.revision,
            public: entry.public,
          })
        : await api('sets', 'POST', document)
      await reload(result.id)
    })
  }
  function create() {
    if (discard()) {
      open(empty())
      mark(true)
    }
  }
  const visible = account.sets.filter((s) =>
    s.name.toLowerCase().includes(search.trim().toLowerCase()),
  )
  return (
    <div className="layout" inert={busy}>
      <aside>
        <Brand />
        <button className="primary" onClick={create}>
          <Plus />
          Новый набор
        </button>
        <button
          onClick={() => {
            if (discard()) {
              fail('')
              show('claim')
            }
          }}
        >
          <KeyRound />
          Открыть по UID
        </button>
        <div className="row caption">
          Наборы · {account.sets.length}
          <button
            className="icon"
            title="Обновить список"
            onClick={() => discard() && run(() => reload())}
          >
            <RefreshCw />
          </button>
        </div>
        <div className="search">
          <Search />
          <input
            aria-label="Поиск"
            placeholder="Поиск по названию"
            value={search}
            onChange={(e) => filter(e.target.value)}
          />
        </div>
        <nav>
          {visible.map((s) => (
            <button
              key={s.id}
              aria-current={s.id === entry?.id}
              onClick={() =>
                discard() && run(async () => open(await api('sets/' + s.id)))
              }
            >
              <strong>{s.name}</strong>
              <small>
                {s.public ? <Globe2 /> : <LockKeyhole />}
                {s.public ? 'Публичный' : 'Частный'} · {s.count}{' '}
                {s.mobile && <Smartphone />}
              </small>
            </button>
          ))}
          {!visible.length && (
            <small>
              {search ? 'Ничего не найдено' : 'Здесь появятся ваши наборы'}
            </small>
          )}
        </nav>
        <div className="row account">
          <span>{account.login}</span>
          <button
            className="icon"
            title="Выйти"
            onClick={() =>
              discard() &&
              run(async () => {
                await api('logout', 'POST', {})
                accountSet(null)
                open(null)
              })
            }
          >
            <LogOut />
          </button>
        </div>
      </aside>
      <main>
        {error && !dialog && <p role="alert">{error}</p>}
        {!entry ? (
          <div className="empty">
            <Layers />
            <h1>Наборы практик</h1>
            <p>Создайте первый набор или откройте его по UID.</p>
            <button className="primary" onClick={create}>
              <Plus />
              Создать набор
            </button>
          </div>
        ) : (
          <form className="stack" onSubmit={save}>
            <header className="row wrap">
              <div>
                <div className="caption">
                  {entry.mobile ? 'Загружено с телефона' : 'Редактор набора'}
                </div>
                <h1>{doc.name || 'Новый набор'}</h1>
              </div>
              <div className="line">
                {entry.id && (
                  <button type="button" onClick={() => show('codes')}>
                    <Share2 />
                    Доступ
                  </button>
                )}
                <button disabled={!dirty} className="primary">
                  <Check />
                  {dirty ? 'Сохранить' : 'Сохранено'}
                </button>
              </div>
            </header>
            <section className="card stack">
              <div className="row wrap">
                <h2>О наборе</h2>
                {entry.id ? (
                  <label className="check">
                    <input
                      type="checkbox"
                      checked={entry.public}
                      onChange={(e) => {
                        select({ ...entry, public: e.target.checked })
                        mark(true)
                      }}
                    />
                    Показывать всем в приложении
                  </label>
                ) : (
                  <small>
                    <LockKeyhole />
                    После создания набор будет частным
                  </small>
                )}
              </div>
              <div className="pair">
                <label>
                  Название *
                  <input
                    maxLength="200"
                    value={doc.name}
                    required
                    placeholder="Например, Утренняя йога"
                    onChange={(e) => change({ name: e.target.value })}
                  />
                </label>
                <label>
                  Ссылка на страницу
                  <input
                    type="url"
                    maxLength="2048"
                    placeholder="https://"
                    value={doc.url}
                    onChange={(e) => change({ url: e.target.value })}
                  />
                </label>
              </div>
              <label>
                Описание
                <textarea
                  rows="3"
                  maxLength="4000"
                  placeholder="Для кого этот набор и как им пользоваться"
                  value={doc.description}
                  onChange={(e) => change({ description: e.target.value })}
                />
              </label>
            </section>
            <section className="card">
              <div className="row wrap">
                <h2>Практики · {items.length}</h2>
                <button
                  type="button"
                  disabled={items.length >= 500}
                  onClick={() => show(items.length)}
                >
                  <Plus />
                  Добавить практику
                </button>
              </div>
              {!items.length && (
                <p className="hint">
                  Добавьте обычные практики с таймером, чтобы объединить их в
                  последовательность.
                </p>
              )}
              {items.map((p, i) => (
                <div key={p.id} className="line practice">
                  <span className="number">{i + 1}</span>
                  <button
                    type="button"
                    className="title"
                    onClick={() => show(i)}
                  >
                    <strong>{p.ru}</strong>
                    <small>{p.en}</small>
                  </button>
                  <small>
                    {p.steps.length ? (
                      <>
                        <Layers />
                        Этапов · {p.steps.length}
                      </>
                    ) : (
                      <>
                        {p.timed && <Timer />}
                        {p.unitLabel || metrics[p.source]}
                      </>
                    )}
                  </small>
                  <Arrows
                    items={items}
                    i={i}
                    change={(practices) => change({ practices })}
                  />
                  <button
                    className="icon"
                    type="button"
                    title="Изменить"
                    onClick={() => show(i)}
                  >
                    <Pencil />
                  </button>
                </div>
              ))}
            </section>
            {entry.id && (
              <div className="row wrap">
                <small>
                  {entry.mobile
                    ? 'Редактируют администраторы, получившие UID'
                    : 'Редактируют создатель и администраторы с доступом'}
                </small>
                <button
                  type="button"
                  className="danger"
                  onClick={() => {
                    if (
                      confirm(
                        'Удалить набор с сервера для всех? Скачанные копии сохранятся.',
                      )
                    )
                      run(async () => {
                        await api('sets/' + entry.id, 'DELETE', {
                          revision: entry.revision,
                        })
                        await reload()
                      })
                  }}
                >
                  <Trash2 />
                  Удалить набор
                </button>
              </div>
            )}
          </form>
        )}
      </main>
      {dialog === 'codes' && <Codes entry={entry} close={() => show(null)} />}
      {dialog === 'claim' && (
        <Dialog
          title="Открыть по UID"
          close={() => {
            show(null)
            fail('')
          }}
        >
          <form
            className="stack"
            onSubmit={(e) => {
              e.preventDefault()
              const uid = e.target.elements.uid.value.trim()
              run(async () => {
                const result = await api('claim', 'POST', { uid })
                await reload(result.id)
              })
            }}
          >
            <label>
              UID с телефона или админский UID
              <input required name="uid" autoFocus />
            </label>
            {error && <p role="alert">{error}</p>}
            <button className="primary">Получить доступ</button>
          </form>
        </Dialog>
      )}
      {typeof dialog === 'number' && (
        <PracticeEditor
          original={items[dialog]}
          items={items}
          close={() => show(null)}
          apply={(p) => {
            const practices = items.slice()
            if (p) practices[dialog] = p
            else practices.splice(dialog, 1)
            change({ practices })
            show(null)
          }}
        />
      )}
    </div>
  )
}

createRoot(document.getElementById('root')).render(<App />)
