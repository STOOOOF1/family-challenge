import { HashRouter, Navigate, Route, Routes } from 'react-router-dom'
import { ThemeProvider, ToastProvider } from './components/ui'
import { readSession } from './lib/supabase'
import Login from './pages/Login'
import Home from './pages/Home'
import Admin from './pages/Admin'

function Root() {
  const session = readSession()
  return (
    <Routes>
      <Route path="/login" element={session ? <Navigate to="/" replace /> : <Login />} />
      <Route path="/" element={session ? <Home /> : <Navigate to="/login" replace />} />
      <Route path="/admin" element={session?.member.is_admin ? <Admin /> : <Navigate to="/" replace />} />
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  )
}

export default function App() {
  return (
    <ThemeProvider>
      <HashRouter>
        <ToastProvider>
          <Root />
        </ToastProvider>
      </HashRouter>
    </ThemeProvider>
  )
}
