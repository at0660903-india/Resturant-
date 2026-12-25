'use client';
import { useState } from 'react';
import { db } from '../lib/db';
export default function Home() {
  const [email, setEmail] = useState(''), [password, setPassword] = useState(''), [msg, setMsg] = useState('');
  async function go(signup: boolean) {
    const c = { email, password };
    const { data, error } = signup ? await db.auth.signUp({ ...c, options: { emailRedirectTo: location.origin + '/dashboard' } }) : await db.auth.signInWithPassword(c);
    if (error) return setMsg(error.message);
    if (data.session) location.href = '/dashboard'; else setMsg('Check your email to confirm your account.');
  }
  return <section><h1>RestaurantOS</h1><p>QR ordering and kitchen display. 15-day free trial.</p>
    <input type="email" placeholder="Email" onChange={e => setEmail(e.target.value)} />
    <input type="password" placeholder="Password" onChange={e => setPassword(e.target.value)} />
    <div><button onClick={() => go(false)}>Login</button><button onClick={() => go(true)}>Register</button></div><p>{msg}</p></section>;
}
