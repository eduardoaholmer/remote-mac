import { act, fireEvent, render, screen, within } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi, type MockInstance } from 'vitest'
import { App } from './App'
import type { Modifier, SystemStatus } from '@remote-mac/protocol'
import { remote } from './services/remote'
import { useConnection } from './stores/connection'
import { DEFAULT_TRACKPAD, useSettings } from './stores/settings'

beforeEach(() => {
  vi.stubGlobal('matchMedia', () => ({ matches: false }))
  vi.stubGlobal('ResizeObserver', class { observe() {} disconnect() {} })
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue(null)
  window.location.hash = ''
  useConnection.setState(useConnection.getInitialState())
  useSettings.setState({ trackpad: DEFAULT_TRACKPAD })
})

const goTo = (name: string) =>
  fireEvent.click(within(screen.getByRole('navigation')).getByRole('button', { name }))
const tape = () => screen.queryAllByRole('listitem').filter((li) => !li.closest('nav')).map((li) => li.textContent)
const press = (name: string | RegExp) => fireEvent.pointerDown(screen.getByRole('button', { name }), { button: 0 })

describe('dashboard', () => {
  it('não inventa dados do Mac', () => {
    render(<App />)
    expect(screen.getByRole('status').textContent).toBe('Desconectado')
    expect(screen.getAllByText('Sem dados')).toHaveLength(3)
    expect(screen.getAllByText('Não verificada')).toHaveLength(2)
  })

  it('não cria histórico ao trocar de aba', () => {
    render(<App />)
    const before = window.history.length
    goTo('Trackpad')
    goTo('Teclado')
    expect(window.location.hash).toBe('#teclado')
    expect(window.history.length).toBe(before)
  })
})

const system: SystemStatus = {
  macName: 'Mac do Edu',
  battery: { level: 73, charging: true },
  wifi: 'connected',
  uptimeSeconds: 93_600,
  permissions: { accessibility: true, screenRecording: false },
}
const connected = {
  link: 'connected',
  credentials: { deviceId: 'd', token: 't', macName: 'Mac do Edu', lastConnectedAt: Date.now() },
  capabilities: ['input.mouse', 'input.keyboard'],
  control: { state: 'unlocked', grant: 'g' },
  system,
} as const

describe('conexão', () => {
  it('mostra os dados que o Mac enviou', () => {
    useConnection.setState({ ...connected, capabilities: [...connected.capabilities] })
    render(<App />)
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Mac do Edu')
    for (const text of ['73%, carregando', '1 d 2 h', 'Liberada', 'Pendente']) expect(screen.getByText(text)).toBeDefined()
    expect(screen.queryByLabelText('Parear com o Mac')).toBeNull()
  })

  it('sem Acessibilidade, avisa que falta permissão e não diz que controla o cursor', () => {
    useConnection.setState({
      ...connected,
      capabilities: [...connected.capabilities],
      system: { ...system, permissions: { accessibility: false, screenRecording: false } },
    })
    render(<App />)
    expect(screen.getByRole('status').textContent).toBe('Permissão necessária')
    goTo('Trackpad')
    expect(screen.getByText(/não está sendo controlado/)).toBeDefined()
  })

  it('sem Face ID, não diz que controla o cursor', () => {
    useConnection.setState({
      ...connected,
      capabilities: [...connected.capabilities],
      control: { state: 'locked', challenge: 'c', credentialId: 'k' },
    })
    render(<App />)
    goTo('Trackpad')
    expect(screen.getByRole('button', { name: 'Liberar com Face ID' })).toBeDefined()
    expect(screen.getByText(/não está sendo controlado/)).toBeDefined()
  })

  it('sem HTTPS, explica em vez de oferecer um pareamento que falharia', () => {
    vi.stubGlobal('isSecureContext', false)
    render(<App />)
    expect(screen.getByText(/Para parear, abra o app pelo endereço/)).toBeDefined()
    expect(screen.queryByRole('button', { name: 'Parear' })).toBeNull()
  })
})

describe('teclado', () => {
  let pressKey: MockInstance<(key: string, modifiers?: readonly Modifier[]) => boolean>
  let typeText: MockInstance<(text: string) => boolean>
  beforeEach(() => {
    useConnection.setState({ ...connected, capabilities: [...connected.capabilities] })
    pressKey = vi.spyOn(remote, 'pressKey').mockReturnValue(true)
    typeText = vi.spyOn(remote, 'typeText').mockReturnValue(true)
  })

  it('sem controle, explica e guarda o que foi escrito', () => {
    typeText.mockReturnValue(false)
    useConnection.setState({ capabilities: ['input.mouse'] })
    render(<App />)
    goTo('Teclado')
    expect(screen.getByText(/Ligue Teclado para este iPhone/)).toBeDefined()
    const field = screen.getByLabelText<HTMLInputElement>('Texto para o Mac')
    fireEvent.change(field, { target: { value: 'oi' } })
    fireEvent.submit(field)
    expect(field.value).toBe('oi')
    expect(tape()).toEqual([])
  })

  it('com o campo vazio, enviar vale como Enter', () => {
    render(<App />)
    goTo('Teclado')
    fireEvent.keyDown(screen.getByLabelText('Texto para o Mac'), { key: 'Enter' })
    expect(pressKey).toHaveBeenCalledWith('return', [])
  })

  it('com modificador ativo, a letra digitada vira atalho', () => {
    render(<App />)
    goTo('Teclado')
    fireEvent.click(screen.getByRole('button', { name: /^Command/ }))
    const field = screen.getByLabelText<HTMLInputElement>('Texto para o Mac')
    fireEvent.change(field, { target: { value: 's' } })
    expect(tape()).toEqual(['⌘ S'])
    expect(pressKey).toHaveBeenCalledWith('s', ['command'])
    expect(field.value).toBe('')
    fireEvent.change(field, { target: { value: 's' } })
    expect(field.value).toBe('s')
  })

  it('repete setas seguradas e para ao soltar', () => {
    vi.useFakeTimers()
    render(<App />)
    goTo('Teclado')
    press('Seta para cima')
    act(() => { vi.advanceTimersByTime(600) })
    const count = tape().length
    expect(count).toBeGreaterThan(2)
    fireEvent.pointerUp(screen.getByRole('button', { name: 'Seta para cima' }))
    act(() => { vi.advanceTimersByTime(600) })
    expect(tape()).toHaveLength(count)
    vi.useRealTimers()
  })

  it('não mostra nem grava o texto enviado', () => {
    render(<App />)
    goTo('Teclado')
    const field = screen.getByLabelText('Texto para o Mac')
    fireEvent.change(field, { target: { value: 'segredo' } })
    fireEvent.submit(field)
    expect(typeText).toHaveBeenCalledWith('segredo')
    expect(tape()).toEqual(['Texto'])
    expect(document.body.innerHTML).not.toContain('segredo')
    expect(JSON.stringify({ ...localStorage })).not.toContain('segredo')
  })
})
