import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { App } from './App'
import { startRemote } from './services/remote'
import { reloadOnUpdate } from './services/updates'
import './styles/index.css'

const root = document.getElementById('root')
if (!root) throw new Error('Elemento #root não encontrado')

startRemote()
reloadOnUpdate()

createRoot(root).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
