import React, { useEffect, useRef, useState } from 'react'
import { ArrowDown, ArrowUp, Plus, Trash2, X } from 'lucide-react'

export const metrics = {
  completion: 'Выполнение',
  minutes: 'Минуты',
  kilometers: 'Километры',
  quantity: 'Свой показатель',
}

export function Dialog({ title, close, children }) {
  const ref = useRef()
  useEffect(() => {
    ref.current.showModal()
  }, [])
  return (
    <dialog ref={ref} onCancel={close} aria-label={title}>
      <div className="row">
        <h2>{title}</h2>
        <button className="icon" aria-label="Закрыть" onClick={close}>
          <X />
        </button>
      </div>
      {children}
    </dialog>
  )
}

export function move(items, from, to) {
  const result = items.slice()
  result.splice(to, 0, ...result.splice(from, 1))
  return result
}

export function Arrows({ items, i, change }) {
  return (
    <>
      <button
        type="button"
        className="icon"
        title="Вверх"
        disabled={!i}
        onClick={() => change(move(items, i, i - 1))}
      >
        <ArrowUp />
      </button>
      <button
        type="button"
        className="icon"
        title="Вниз"
        disabled={i === items.length - 1}
        onClick={() => change(move(items, i, i + 1))}
      >
        <ArrowDown />
      </button>
    </>
  )
}

export function PracticeEditor({ original, items, apply, close }) {
  const [p, set] = useState(
    () =>
      original ?? {
        id: crypto.randomUUID(),
        ru: '',
        en: '',
        timed: false,
        supportsTicks: false,
        ticksByDefault: false,
        source: 'completion',
        coefficient: 1,
        unitLabel: null,
        steps: [],
      },
  )
  const [composite, mode] = useState(p.steps.length > 0)
  const [error, fail] = useState('')
  const patch = (fields) => set({ ...p, ...fields })
  const used = items.some((item) =>
    item.steps.some((s) => s.practiceId === p.id),
  )
  const options = items.filter(
    (item) => item.timed && !item.steps.length && item.id !== p.id,
  )
  const steps = (value) => patch({ steps: value })
  function submit(e) {
    e.preventDefault()
    const ru = p.ru.trim() || p.en.trim(),
      en = p.en.trim() || ru
    if (!ru) return fail('Укажите название хотя бы на одном языке.')
    if (composite && !p.steps.length) return fail('Добавьте хотя бы один этап.')
    if (!composite && p.source === 'quantity' && !p.unitLabel?.trim())
      return fail('Укажите единицу измерения.')
    apply({
      ...p,
      ru,
      en,
      timed: composite || p.timed,
      supportsTicks: !composite && p.timed && p.supportsTicks,
      ticksByDefault:
        !composite && p.timed && p.supportsTicks && p.ticksByDefault,
      source: composite ? 'completion' : p.source,
      coefficient: composite ? 0 : Number(p.coefficient),
      unitLabel:
        !composite && p.source === 'quantity' ? p.unitLabel.trim() : null,
      steps: composite
        ? p.steps.map((s) => ({
            ...s,
            seconds: Number(s.seconds),
            tickSeconds: s.tickSeconds == null ? null : Number(s.tickSeconds),
          }))
        : [],
    })
  }
  return (
    <Dialog
      title={original ? 'Изменить практику' : 'Новая практика'}
      close={close}
    >
      <form onSubmit={submit} className="stack">
        <div className="pair">
          <label>
            На русском
            <input
              autoFocus
              maxLength="200"
              value={p.ru}
              onChange={(e) => patch({ ru: e.target.value })}
            />
          </label>
          <label>
            На английском
            <input
              maxLength="200"
              value={p.en}
              onChange={(e) => patch({ en: e.target.value })}
            />
          </label>
        </div>
        {used ? (
          <small>
            Практика входит в последовательность. Сначала уберите её из этапов,
            чтобы отключить таймер или поменять тип.
          </small>
        ) : (
          <label className="check">
            <input
              type="checkbox"
              checked={composite}
              onChange={(e) => mode(e.target.checked)}
            />
            Составная практика
          </label>
        )}
        {composite ? (
          <>
            <h3>Этапы</h3>
            {!options.length && (
              <small>Сначала создайте обычную практику с таймером.</small>
            )}
            {p.steps.map((s, i) => {
              const update = (fields) =>
                steps(
                  p.steps.map((v, j) => (j === i ? { ...v, ...fields } : v)),
                )
              return (
                <div key={i} className="stack">
                  <div className="line">
                    <span>{i + 1}.</span>
                    <select
                      aria-label="Практика"
                      value={s.practiceId}
                      onChange={(e) => update({ practiceId: e.target.value })}
                    >
                      {options.map((o) => (
                        <option key={o.id} value={o.id}>
                          {o.ru}
                        </option>
                      ))}
                    </select>
                    <input
                      aria-label="Минуты"
                      className="minutes"
                      type="number"
                      min="1"
                      max="35791394"
                      required
                      value={s.seconds === '' ? '' : s.seconds / 60}
                      onChange={(e) =>
                        update({
                          seconds:
                            e.target.value === ''
                              ? ''
                              : Number(e.target.value) * 60,
                        })
                      }
                    />
                    мин
                    <Arrows items={p.steps} i={i} change={steps} />
                    <button
                      type="button"
                      className="icon danger"
                      title="Убрать этап"
                      onClick={() => steps(p.steps.filter((_, j) => i !== j))}
                    >
                      <X />
                    </button>
                  </div>
                  <div className="line wrap step-ticks">
                    Тики
                    <select
                      aria-label={`Тики этапа ${i + 1}`}
                      value={s.tickSeconds == null ? 'inherit' : s.tickSeconds === 0 ? 'off' : 'on'}
                      onChange={(e) => update({
                        tickSeconds: { inherit: null, off: 0, on: 30 }[e.target.value],
                      })}
                    >
                      <option value="inherit">Как в таймере практики</option>
                      <option value="off">Выключены</option>
                      <option value="on">С интервалом</option>
                    </select>
                    {s.tickSeconds != null && s.tickSeconds !== 0 && (
                      <>
                        <input
                          aria-label={`Интервал тиков этапа ${i + 1}, сек`}
                          className="minutes"
                          type="number"
                          min="1"
                          max="2147483647"
                          required
                          value={s.tickSeconds}
                          onChange={(e) => update({
                            tickSeconds: e.target.value,
                          })}
                        />
                        сек
                      </>
                    )}
                  </div>
                </div>
              )
            })}
            <button
              type="button"
              disabled={!options.length || p.steps.length >= 500}
              onClick={() =>
                steps([...p.steps, { practiceId: options[0].id, seconds: 300 }])
              }
            >
              <Plus />
              Добавить этап
            </button>
          </>
        ) : (
          <>
            <div className="line wrap">
              <label className="check">
                <input
                  disabled={used}
                  type="checkbox"
                  checked={p.timed}
                  onChange={(e) => patch({ timed: e.target.checked })}
                />
                Таймер
              </label>
              {p.timed && (
                <label className="check">
                  <input
                    type="checkbox"
                    checked={p.supportsTicks}
                    onChange={(e) => patch({ supportsTicks: e.target.checked })}
                  />
                  Интервальные тики
                </label>
              )}
              {p.timed && p.supportsTicks && (
                <label className="check">
                  <input
                    type="checkbox"
                    checked={p.ticksByDefault}
                    onChange={(e) =>
                      patch({ ticksByDefault: e.target.checked })
                    }
                  />
                  Включать сразу
                </label>
              )}
            </div>
            <div className="pair">
              <label>
                Показатель
                <select
                  value={p.source}
                  onChange={(e) => patch({ source: e.target.value })}
                >
                  {Object.entries(metrics).map(([id, title]) => (
                    <option value={id} key={id}>
                      {title}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Коэффициент
                <input
                  type="number"
                  min="0"
                  max="1000000"
                  step="any"
                  required
                  value={p.coefficient}
                  onChange={(e) => patch({ coefficient: e.target.value })}
                />
              </label>
            </div>
            {p.source === 'quantity' && (
              <label>
                Единица измерения
                <input
                  maxLength="200"
                  required
                  placeholder="Например, повторения"
                  value={p.unitLabel ?? ''}
                  onChange={(e) => patch({ unitLabel: e.target.value })}
                />
              </label>
            )}
          </>
        )}
        {error && <p role="alert">{error}</p>}
        <div className="row">
          <button
            type="button"
            className="danger"
            disabled={!original || used}
            onClick={() => confirm('Убрать практику из набора?') && apply(null)}
          >
            <Trash2 />
            Удалить
          </button>
          <button className="primary">Применить</button>
        </div>
      </form>
    </Dialog>
  )
}
