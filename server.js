const express = require('express');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const Database = require('better-sqlite3');
const cookieParser = require('cookie-parser');
const crypto = require('crypto');
const path = require('path');

const app = express();
const PORT = Number(process.env.PORT || 3000);
const JWT_SECRET = process.env.JWT_SECRET;
if (!JWT_SECRET || JWT_SECRET.length < 32) {
  console.error('Set JWT_SECRET to a random secret of at least 32 characters.');
  process.exit(1);
}
const db = new Database(process.env.DB_FILE || path.join(__dirname, 'crown.sqlite'));
db.pragma('journal_mode = WAL');
db.exec(`
CREATE TABLE IF NOT EXISTS users (
 id INTEGER PRIMARY KEY AUTOINCREMENT,
 username TEXT NOT NULL COLLATE NOCASE UNIQUE,
 email TEXT NOT NULL COLLATE NOCASE UNIQUE,
 password_hash TEXT NOT NULL,
 referral_code TEXT NOT NULL UNIQUE,
 referred_by INTEGER REFERENCES users(id),
 balance INTEGER NOT NULL DEFAULT 1000,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_users_referred_by ON users(referred_by);
`);
app.disable('x-powered-by');
app.use(helmet({ contentSecurityPolicy: false }));
app.use(express.json({limit:'20kb'}));
app.use(cookieParser());
app.use('/api/auth', rateLimit({windowMs:15*60*1000,limit:30,standardHeaders:true,legacyHeaders:false}));

const cookieOptions = {
 httpOnly: true, sameSite: 'lax',
 secure: process.env.NODE_ENV === 'production',
 maxAge: 7*24*60*60*1000, path: '/'
};
function safeUser(row) {
 return {id:row.id,username:row.username,email:row.email,referralCode:row.referral_code,balance:row.balance,createdAt:row.created_at};
}
function signUser(row) {
 const token=jwt.sign({sub:String(row.id)},JWT_SECRET,{expiresIn:'7d'});
 return token;
}
function authRequired(req,res,next) {
 try {
  const token=req.cookies.crown_session;
  if(!token) return res.status(401).json({error:'Нужно войти в аккаунт.'});
  const payload=jwt.verify(token,JWT_SECRET);
  const user=db.prepare('SELECT * FROM users WHERE id=?').get(Number(payload.sub));
  if(!user) return res.status(401).json({error:'Аккаунт не найден.'});
  req.user=user; next();
 } catch(e) { return res.status(401).json({error:'Сессия истекла. Войди снова.'}); }
}
function makeReferralCode(){return crypto.randomBytes(5).toString('hex').toUpperCase()}
app.post('/api/auth/register',(req,res)=>{
 const username=String(req.body.username||'').trim();
 const email=String(req.body.email||'').trim().toLowerCase();
 const password=String(req.body.password||'');
 const referral=String(req.body.referralCode||'').trim().toUpperCase();
 if(!/^[a-zA-Z0-9_]{3,24}$/.test(username)) return res.status(400).json({error:'Логин: 3–24 символа, латиница, цифры или _.'});
 if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return res.status(400).json({error:'Укажи корректную электронную почту.'});
 if(password.length<8 || password.length>128) return res.status(400).json({error:'Пароль должен содержать от 8 до 128 символов.'});
 const exists=db.prepare('SELECT id FROM users WHERE username=? OR email=?').get(username,email);
 if(exists) return res.status(409).json({error:'Этот логин или email уже зарегистрирован.'});
 let referredBy=null;
 if(referral){
  const inviter=db.prepare('SELECT id FROM users WHERE referral_code=?').get(referral);
  if(!inviter) return res.status(400).json({error:'Реферальный код не найден.'});
  referredBy=inviter.id;
 }
 const hash=bcrypt.hashSync(password,12);
 let row;
 try {
  const result=db.prepare('INSERT INTO users(username,email,password_hash,referral_code,referred_by) VALUES(?,?,?,?,?)')
   .run(username,email,hash,makeReferralCode(),referredBy);
  row=db.prepare('SELECT * FROM users WHERE id=?').get(result.lastInsertRowid);
 } catch(e){return res.status(409).json({error:'Не удалось создать аккаунт. Проверь логин и email.'})}
 res.cookie('crown_session',signUser(row),cookieOptions);
 return res.status(201).json({user:safeUser(row)});
});
app.post('/api/auth/login',(req,res)=>{
 const username=String(req.body.username||'').trim();
 const password=String(req.body.password||'');
 const row=db.prepare('SELECT * FROM users WHERE username=? COLLATE NOCASE').get(username);
 if(!row || !bcrypt.compareSync(password,row.password_hash)) return res.status(401).json({error:'Неверный логин или пароль.'});
 res.cookie('crown_session',signUser(row),cookieOptions);
 res.json({user:safeUser(row)});
});
app.get('/api/auth/me',authRequired,(req,res)=>res.json({user:safeUser(req.user)}));
app.post('/api/auth/logout',(req,res)=>{res.clearCookie('crown_session',{...cookieOptions,maxAge:undefined});res.json({ok:true})});
app.get('/api/referrals/me',authRequired,(req,res)=>{
 const count=db.prepare('SELECT COUNT(*) AS count FROM users WHERE referred_by=?').get(req.user.id).count;
 res.json({referralCode:req.user.referral_code,invitedCount:count});
});
app.use(express.static(path.join(__dirname,'public')));
app.get('*',(req,res)=>res.sendFile(path.join(__dirname,'public','index.html')));
app.listen(PORT,()=>console.log(`CROWN CASINO demo server listening on :${PORT}`));
