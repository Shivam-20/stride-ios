import express from 'express';
import helmet from 'helmet';
import {rateLimit} from 'express-rate-limit';
import mysql from 'mysql2/promise';
import {createRemoteJWKSet,jwtVerify,importPKCS8,SignJWT} from 'jose';
import {AppStoreServerAPIClient,Environment,SignedDataVerifier,Status} from '@apple/app-store-server-library';
import {randomBytes,createHash,createHmac,createCipheriv,createDecipheriv} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {emptyArchive,mergeArchives,validateArchive} from './archive.mjs';
import {validateGroupCommand,requiresPremium,executeGroupCommand} from './groups.mjs';

const required = name => {const value=process.env[name];if(!value)throw new Error('Missing '+name);return value};
const secret = name => {const b=Buffer.from(required(name),'base64');if(b.length!==32)throw new Error(name+' must decode to 32 bytes');return b};
const bundle=required('APPLE_BUNDLE_ID'), team=required('APPLE_TEAM_ID'), signKeyId=required('APPLE_SIGN_IN_KEY_ID');
const signKey=await importPKCS8(readFileSync(required('APPLE_SIGN_IN_KEY_FILE'),'utf8'),'ES256');
const env=required('APP_STORE_ENVIRONMENT');
if(!['Sandbox','Production'].includes(env))throw new Error('Choose Sandbox or Production explicitly');
const environment=env==='Production'?Environment.PRODUCTION:Environment.SANDBOX;
const appAppleId=env==='Production'?Number(required('APP_APPLE_ID')):undefined;
if(env==='Production'&&!Number.isSafeInteger(appAppleId))throw new Error('APP_APPLE_ID must be the numeric App Store app ID');
const products=new Set([required('STRIDE_MONTHLY_PRODUCT_ID'),required('STRIDE_ANNUAL_PRODUCT_ID')]);
const verifier=new SignedDataVerifier(required('APPLE_ROOT_CA_FILES').split(',').map(p=>readFileSync(p.trim())),true,environment,bundle,appAppleId);
const appleStore=new AppStoreServerAPIClient(readFileSync(required('APP_STORE_KEY_FILE'),'utf8'),required('APP_STORE_KEY_ID'),required('APP_STORE_ISSUER_ID'),bundle,environment);
const authKeys=createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'));
const hmacKey=secret('ACCOUNT_ID_KEY'), encryptionKey=secret('TOKEN_ENCRYPTION_KEY');
const dbHost=process.env.DB_HOST||'127.0.0.1';
const ca=process.env.DB_TLS_CA_FILE?readFileSync(process.env.DB_TLS_CA_FILE):undefined;
if(!['localhost','127.0.0.1','::1'].includes(dbHost)&&!ca)throw new Error('Remote MySQL requires a trusted CA');
const pool=mysql.createPool({host:dbHost,port:Number(process.env.DB_PORT||3306),user:required('DB_USER'),password:required('DB_PASSWORD'),database:process.env.DB_NAME||'stride',connectionLimit:10,
  ...(ca?{ssl:{ca,rejectUnauthorized:true}}:{})});
const digest=s=>createHash('sha256').update(s).digest();
const random=()=>randomBytes(32).toString('base64url');
const err=(status,code)=>Object.assign(new Error(code),{status,code});
const accountID=sub=>{const b=createHmac('sha256',hmacKey).update('stride-account:'+sub).digest().subarray(0,16);b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;const x=b.toString('hex');return [x.slice(0,8),x.slice(8,12),x.slice(12,16),x.slice(16,20),x.slice(20)].join('-')};
const seal=(text,id)=>{const iv=randomBytes(12),c=createCipheriv('aes-256-gcm',encryptionKey,iv);c.setAAD(Buffer.from(id));const data=Buffer.concat([c.update(text,'utf8'),c.final()]);return [iv,c.getAuthTag(),data].map(x=>x.toString('base64')).join('.')};
const unseal=(text,id)=>{const [iv,tag,data]=text.split('.').map(x=>Buffer.from(x,'base64'));const d=createDecipheriv('aes-256-gcm',encryptionKey,iv);d.setAAD(Buffer.from(id));d.setAuthTag(tag);return Buffer.concat([d.update(data),d.final()]).toString('utf8')};
async function appleClientSecret(){
  return new SignJWT({}).setProtectedHeader({alg:'ES256',kid:signKeyId}).setIssuer(team).setSubject(bundle)
    .setAudience('https://appleid.apple.com').setIssuedAt().setExpirationTime('5m').sign(signKey);
}
async function applePost(path,values){
  const response=await fetch('https://appleid.apple.com/auth/'+path,{method:'POST',headers:{'content-type':'application/x-www-form-urlencoded'},body:new URLSearchParams(values),signal:AbortSignal.timeout(15000)});
  if(!response.ok)throw err(502,'apple_service_unavailable');
  return path==='token'?response.json():null;
}

const app=express();
app.disable('x-powered-by');
app.set('trust proxy',process.env.TRUST_PROXY==='1'?1:false);
app.use(helmet());
app.use(rateLimit({windowMs:60_000,limit:90,standardHeaders:'draft-8',legacyHeaders:false}));
app.use(express.json({limit:'12mb',strict:true}));
const authLimit=rateLimit({windowMs:60_000,limit:12,standardHeaders:'draft-8',legacyHeaders:false});
app.get('/healthz',(_req,res)=>res.json({ok:true}));
app.post('/v1/auth/challenge',authLimit,async (_req,res)=>{
  const nonce=random();
  await pool.execute('DELETE FROM auth_challenges WHERE expires_at < NOW()');
  await pool.execute('INSERT INTO auth_challenges(nonce_hash,expires_at) VALUES(?,DATE_ADD(NOW(),INTERVAL 5 MINUTE))',[digest(nonce)]);
  res.json({nonce});
});
app.post('/v1/auth/apple',authLimit,async (req,res)=>{
  const {identityToken,authorizationCode,nonce}=req.body??{};
  if(typeof identityToken!=='string'||identityToken.length>20000||typeof authorizationCode!=='string'||authorizationCode.length>5000||typeof nonce!=='string'||nonce.length!==43)throw err(400,'invalid_credentials');
  let payload;
  try {({payload}=await jwtVerify(identityToken,authKeys,{issuer:'https://appleid.apple.com',audience:bundle,maxTokenAge:'10m',algorithms:['RS256']}));}
  catch {throw err(401,'invalid_apple_identity')}
  if(typeof payload.sub!=='string'||payload.nonce!==nonce)throw err(401,'invalid_apple_identity');
  const [consumed]=await pool.execute('DELETE FROM auth_challenges WHERE nonce_hash=? AND expires_at>NOW()',[digest(nonce)]);
  if(consumed.affectedRows!==1)throw err(401,'expired_or_used_challenge');
  const exchange=await applePost('token',{client_id:bundle,client_secret:await appleClientSecret(),code:authorizationCode,grant_type:'authorization_code'});
  if(typeof exchange.id_token!=='string')throw err(401,'invalid_exchange');
  const verified=await jwtVerify(exchange.id_token,authKeys,{issuer:'https://appleid.apple.com',audience:bundle,algorithms:['RS256']});
  if(verified.payload.sub!==payload.sub)throw err(401,'invalid_exchange');
  if(typeof exchange.refresh_token!=='string')throw err(502,'refresh_token_unavailable');
  const id=accountID(payload.sub), encrypted=seal(exchange.refresh_token,id),token=random();
  const conn=await pool.getConnection();
  try{
    await conn.beginTransaction();
    await conn.execute('INSERT INTO accounts(id,apple_sub,encrypted_refresh_token) VALUES(?,?,?) ON DUPLICATE KEY UPDATE encrypted_refresh_token=VALUES(encrypted_refresh_token)',[id,payload.sub,encrypted]);
    const [rows]=await conn.execute('SELECT deleting FROM accounts WHERE id=? FOR UPDATE',[id]);
    if(!rows.length||rows[0].deleting)throw err(409,'account_deletion_in_progress');
    await conn.execute('DELETE FROM sessions WHERE account_id=? AND expires_at<NOW()',[id]);
    await conn.execute('INSERT INTO sessions(token_hash,account_id,expires_at) VALUES(?,?,DATE_ADD(NOW(),INTERVAL 30 DAY))',[digest(token),id]);
    await conn.commit();
    res.json({token,accountToken:id});
  }catch(e){await conn.rollback();throw e}finally{conn.release()}
});
async function authenticate(req,_res,next){
  const header=req.get('authorization')||'';
  const match=/^Bearer ([A-Za-z0-9_-]{43})$/.exec(header);
  if(!match)throw err(401,'authentication_required');
  const hash=digest(match[1]);
  const [rows]=await pool.execute('SELECT a.id,a.deleting FROM sessions s JOIN accounts a ON a.id=s.account_id WHERE s.token_hash=? AND s.expires_at>NOW()',[hash]);
  if(!rows.length||rows[0].deleting)throw err(401,'session_expired');
  req.accountId=rows[0].id;req.sessionHash=hash;next();
}
app.post('/v1/auth/logout',authenticate,async(req,res)=>{
  await pool.execute('DELETE FROM sessions WHERE token_hash=?',[req.sessionHash]);
  res.json({ok:true});
});

// Never trust a client-supplied claimed Premium flag or unverified transaction.
// Query Apple for current entitlement, including grace period, on every sync.
async function assertPremium(jws,account){
  if(typeof jws!=='string'||jws.length>30000)throw err(403,'subscription_required');
  let supplied;
  try{supplied=await verifier.verifyAndDecodeTransaction(jws)}catch{throw err(403,'invalid_purchase')}
  if(!supplied.originalTransactionId||!products.has(supplied.productId)||supplied.appAccountToken?.toLowerCase()!==account)throw err(403,'purchase_account_mismatch');
  let status;
  try{status=await appleStore.getAllSubscriptionStatuses(supplied.originalTransactionId)}
  catch{throw err(503,'subscription_check_unavailable')}
  for(const group of status.data??[]){
    for(const item of group.lastTransactions??[]){
      if(![Status.ACTIVE,Status.BILLING_GRACE_PERIOD].includes(item.status)||!item.signedTransactionInfo)continue;
      try{
        const current=await verifier.verifyAndDecodeTransaction(item.signedTransactionInfo);
        if(current.originalTransactionId===supplied.originalTransactionId&&products.has(current.productId)&&current.appAccountToken?.toLowerCase()===account&&!current.revocationDate&&!current.isUpgraded)return;
      }catch{/* Never grant access if signature verification fails. */}
    }
  }
  throw err(403,'subscription_inactive');
}
const syncLimit=rateLimit({windowMs:60_000,limit:15,standardHeaders:'draft-8',legacyHeaders:false});
app.post('/v1/cloud/sync',syncLimit,authenticate,async(req,res)=>{
  const {transactionJWS,archive}=req.body??{};
  let incoming;
  try{incoming=validateArchive(archive)}catch{throw err(400,'invalid_archive')}
  await assertPremium(transactionJWS,req.accountId);
  const conn=await pool.getConnection();
  try{
    await conn.beginTransaction();
    const [rows]=await conn.execute('SELECT archive_json,deleting FROM accounts WHERE id=? FOR UPDATE',[req.accountId]);
    if(!rows.length||rows[0].deleting)throw err(409,'account_unavailable');
    const previous=rows[0].archive_json?JSON.parse(rows[0].archive_json):emptyArchive();
    let merged;
    try{merged=mergeArchives(previous,incoming)}catch{throw err(413,'archive_limit_or_validation_error')}
    const data=JSON.stringify(merged);
    if(Buffer.byteLength(data)>10*1024*1024)throw err(413,'archive_limit');
    await conn.execute('UPDATE accounts SET archive_json=? WHERE id=?',[data,req.accountId]);
    await conn.commit();
    res.json({archive:merged});
  }catch(e){await conn.rollback();throw e}finally{conn.release()}
});
const groupLimit=rateLimit({windowMs:60_000,limit:20,standardHeaders:'draft-8',legacyHeaders:false});
app.post('/v1/groups/action',groupLimit,authenticate,async(req,res)=>{
  const command=validateGroupCommand(req.body);
  if(requiresPremium(command.action))await assertPremium(req.body.transactionJWS,req.accountId);
  res.json(await executeGroupCommand(pool,req.accountId,command));
});
app.delete('/v1/cloud/account',authenticate,async(req,res)=>{
  const id=req.accountId;
  const [result]=await pool.execute('UPDATE accounts SET deleting=TRUE WHERE id=? AND deleting=FALSE',[id]);
  if(result.affectedRows!==1)throw err(409,'account_unavailable');
  try{
    const [rows]=await pool.execute('SELECT encrypted_refresh_token FROM accounts WHERE id=?',[id]);
    if(!rows.length)throw err(409,'account_unavailable');
    await applePost('revoke',{client_id:bundle,client_secret:await appleClientSecret(),
      token:unseal(rows[0].encrypted_refresh_token,id),token_type_hint:'refresh_token'});
    // Foreign key cascade removes every session; archive and Apple ID are deleted together.
    await pool.execute('DELETE FROM accounts WHERE id=?',[id]);
    res.json({ok:true});
  }catch(e){await pool.execute('UPDATE accounts SET deleting=FALSE WHERE id=?',[id]);throw e}
});
app.use((e,_req,res,_next)=>{
  const status=Number.isInteger(e.status)&&e.status>=400&&e.status<600?e.status:500;
  // Do not log identity tokens, purchase receipts, GPS data or exception payloads.
  if(status>=500) console.error('Stride request failed:',status);
  res.status(status).json({error:status===500?'server_error':(typeof e.code==='string'&&/^[a-z_]+$/.test(e.code)?e.code:'request_error')});
});
const host=process.env.HOST||'127.0.0.1',port=Number(process.env.PORT||4000);
app.listen(port,host,()=>console.log('Stride cloud listening on '+host+':'+port));
