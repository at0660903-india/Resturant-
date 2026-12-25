'use client';
import { useEffect, useState } from 'react';
import QR from 'qrcode';
import { db, rs } from '../../lib/db';
export default function Dashboard() {
  const [r, setR] = useState<any>(undefined), [items, setItems] = useState<any[]>([]), [tables, setTables] = useState<any[]>([]);
  const [orders, setOrders] = useState<any[]>([]), [f, setF] = useState<any>({}), [msg, setMsg] = useState('');
  const set = (k: string) => e => setF({ ...f, [k]: e.target.value });
  async function load() {
    const { data: { session } } = await db.auth.getSession();
    if (!session) return location.replace('/');
    const { data, error } = await db.from('memberships').select('restaurants(*)').eq('user_id', session.user.id).maybeSingle();
    if (error) return setMsg(error.message);
    const x: any = data?.restaurants ?? null; setR(x);
    if (!x) return;
    const day = new Date(); day.setHours(0, 0, 0, 0);
    const [p, t, o] = await Promise.all([
      db.from('products').select('*').eq('restaurant_id', x.id),
      db.from('dining_tables').select('*').eq('restaurant_id', x.id),
      db.from('orders').select('total_paise').eq('restaurant_id', x.id).neq('status', 'cancelled').gte('created_at', day.toISOString())]);
    setItems(p.data || []); setOrders(o.data || []);
    setTables(await Promise.all((t.data || []).map(async v => ({ ...v, qr: await QR.toDataURL(`${location.origin}/q/${v.qr_token}`, { width: 600 }) }))));
  }
  useEffect(() => { load(); }, []);
  const done = ({ error }) => { setMsg(error ? error.message : 'Saved'); load(); };
  async function addDish() {
    const price = Math.round(Number(f.price) * 100);
    if (!f.cat || !f.dish || !(price > 0)) return setMsg('Enter category, dish and price');
    let { data: c } = await db.from('categories').select('id').eq('restaurant_id', r.id).eq('name', f.cat).limit(1).maybeSingle();
    if (!c) { const n = await db.from('categories').insert({ restaurant_id: r.id, name: f.cat }).select('id').single(); if (n.error) return done(n); c = n.data; }
    done(await db.from('products').insert({ restaurant_id: r.id, category_id: c.id, name: f.dish, price_paise: price, is_veg: f.veg !== 'no' }));
  }
  if (r === undefined) return <p>{msg || 'Loading…'}</p>;
  if (!r) return <section><h2>Create your restaurant</h2><input placeholder="Name" onChange={set('name')} /><input placeholder="web-address (a-z, 0-9, -)" onChange={set('slug')} />
    <button onClick={async () => done(await db.rpc('register_restaurant', { p_name: f.name, p_slug: f.slug }))}>Start trial</button><p>{msg}</p></section>;
  const left = Math.max(0, Math.ceil((+new Date(r.trial_ends_at) - Date.now()) / 864e5));
  return <><h1>{r.name}</h1><p>Trial days left: {left} · <a href="/kitchen">Kitchen screen</a></p><p>{msg}</p>
    <section>Today: {orders.length} orders, value {rs(orders.reduce((s, o) => s + o.total_paise, 0))}</section>
    <section><h2>Menu</h2><input placeholder="Category" onChange={set('cat')} /><input placeholder="Dish" onChange={set('dish')} /><input placeholder="Price ₹" type="number" onChange={set('price')} />
      <select onChange={set('veg')}><option value="yes">Veg</option><option value="no">Non-veg</option></select><button onClick={addDish}>Add dish</button>
      {items.map(p => <p key={p.id}>{p.name} · {rs(p.price_paise)} <button onClick={async () => done(await db.from('products').update({ available: !p.available }).eq('id', p.id))}>{p.available ? 'Available' : 'Sold out'}</button></p>)}</section>
    <section><h2>Tables and QR</h2><input placeholder="Table name" onChange={set('table')} /><button onClick={async () => done(await db.from('dining_tables').insert({ restaurant_id: r.id, name: f.table }))}>Add table</button>
      {tables.map(t => <p key={t.id}>{t.name}<br /><img src={t.qr} alt={'QR ' + t.name} /><br /><a href={t.qr} download={`table-${t.name}.png`}>Download QR</a></p>)}</section></>;
}
