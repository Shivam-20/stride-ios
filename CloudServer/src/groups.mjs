import {randomBytes,randomUUID,createHash} from 'node:crypto';

const error=(status,code)=>Object.assign(new Error(code),{status,code});
const uuid=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const invitePattern=/^[a-f0-9]{24}$/i;
const actions=new Set(['list','create','join','board','publish','clear','leave','invite']);
const premiumActions=new Set(['create','join','board','publish','invite']);
export function utcWeekStart(now=new Date()){
  const day=new Date(now);
  day.setUTCHours(0,0,0,0);
  day.setUTCDate(day.getUTCDate()-(day.getUTCDay()+6)%7);
  return day.toISOString().slice(0,10);
}
export function requiresPremium(action){return premiumActions.has(action)}
function label(value,max){
  if(typeof value!=='string')throw error(400,'invalid_label');
  const s=value.trim();
  if(!s||s.length>max||/[\u0000-\u001f\u007f]/.test(s))throw error(400,'invalid_label');
  return s;
}
export function validateGroupCommand(input,now=new Date()){
  if(!input||typeof input!=='object'||!actions.has(input.action))throw error(400,'invalid_group_action');
  const action=input.action,out={action};
  if(['board','publish','clear','leave','invite'].includes(action)){
    if(typeof input.groupID!=='string'||!uuid.test(input.groupID))throw error(400,'invalid_group_id');
    out.groupID=input.groupID.toLowerCase();
  }
  if(action==='create')out.name=label(input.name,60);
  if(action==='create'||action==='join')out.alias=label(input.alias,40);
  if(action==='join'){
    if(typeof input.inviteCode!=='string'||!invitePattern.test(input.inviteCode.trim()))throw error(400,'invalid_invite');
    out.inviteCode=input.inviteCode.trim().toLowerCase();
  }
  if(action==='publish'){
    if(input.weekStart!==utcWeekStart(now)||!Number.isInteger(input.steps)||input.steps<0||input.steps>1_000_000)
      throw error(400,'invalid_weekly_total');
    if(input.confirmShare!==true)throw error(400,'sharing_consent_required');
    out.steps=input.steps;out.weekStart=input.weekStart;
  }
  return out;
}
const hash=value=>createHash('sha256').update(value).digest();
const code=()=>randomBytes(12).toString('hex');

async function listGroups(conn,account){
  const [rows]=await conn.execute(
    'SELECT g.id, g.name, g.owner_id=? AS owned, m.alias FROM stride_groups g JOIN stride_group_members m ON g.id=m.group_id WHERE m.account_id=? ORDER BY g.created_at DESC',
    [account,account]);
  return rows.map(row=>({id:row.id,name:row.name,owned:Boolean(row.owned),alias:row.alias}));
}
async function groupLock(conn,id,account){
  // Always lock the group first. Join, publish, invite and leave share this order.
  const [groups]=await conn.execute('SELECT id,owner_id FROM stride_groups WHERE id=? FOR UPDATE',[id]);
  const [members]=await conn.execute('SELECT alias FROM stride_group_members WHERE group_id=? AND account_id=?',[id,account]);
  if(!groups.length||!members.length)throw error(404,'group_unavailable');
  return groups[0];
}
async function checkAccount(conn,account){
  const [rows]=await conn.execute('SELECT deleting FROM accounts WHERE id=? FOR UPDATE',[account]);
  if(!rows.length||rows[0].deleting)throw error(409,'account_unavailable');
}
async function limitGroups(conn,account){
  const [rows]=await conn.execute('SELECT COUNT(*) AS n FROM stride_group_members WHERE account_id=?',[account]);
  if(Number(rows[0].n)>=10)throw error(409,'group_limit');
}

/** All commands run in a transaction. Invite codes are capability secrets;
 * only a digest is persisted. No member ID, route or daily record is returned.
 */
export async function executeGroupCommand(pool,account,command){
  const conn=await pool.getConnection();
  try{
    await conn.beginTransaction();
    await checkAccount(conn,account);
    const {action,groupID}=command;
    let invitation,board;
    if(action==='create'){
      await limitGroups(conn,account);
      invitation=code();const id=randomUUID();
      await conn.execute('INSERT INTO stride_groups(id,owner_id,name,invite_hash) VALUES(?,?,?,?)',[id,account,command.name,hash(invitation)]);
      await conn.execute('INSERT INTO stride_group_members(group_id,account_id,alias) VALUES(?,?,?)',[id,account,command.alias]);
    }else if(action==='join'){
      const [groups]=await conn.execute('SELECT id FROM stride_groups WHERE invite_hash=? FOR UPDATE',[hash(command.inviteCode)]);
      if(!groups.length)throw error(404,'invite_unavailable');
      const id=groups[0].id;
      const [existing]=await conn.execute('SELECT alias FROM stride_group_members WHERE group_id=? AND account_id=?',[id,account]);
      if(!existing.length){
        await limitGroups(conn,account);
        const [members]=await conn.execute('SELECT COUNT(*) AS n FROM stride_group_members WHERE group_id=?',[id]);
        if(Number(members[0].n)>=20)throw error(409,'group_full');
        await conn.execute('INSERT INTO stride_group_members(group_id,account_id,alias) VALUES(?,?,?)',[id,account,command.alias]);
      }
    }else if(action!=='list'){
      const group=await groupLock(conn,groupID,account);
      if(action==='invite'){
        if(group.owner_id!==account)throw error(403,'owner_required');
        invitation=code();
        await conn.execute('UPDATE stride_groups SET invite_hash=? WHERE id=?',[hash(invitation),groupID]);
      }else if(action==='leave'){
        if(group.owner_id===account)await conn.execute('DELETE FROM stride_groups WHERE id=?',[groupID]);
        else await conn.execute('DELETE FROM stride_group_members WHERE group_id=? AND account_id=?',[groupID,account]);
      }else if(action==='clear'){
        await conn.execute('UPDATE stride_group_members SET weekly_steps=NULL,week_start=NULL WHERE group_id=? AND account_id=?',[groupID,account]);
      }else if(action==='publish'){
        await conn.execute('UPDATE stride_group_members SET weekly_steps=?,week_start=? WHERE group_id=? AND account_id=?',[command.steps,command.weekStart,groupID,account]);
      }
      if(action==='board'||action==='publish'){
        // Do not disclose historical or unpublished totals.
        const [rows]=await conn.execute(
          'SELECT alias, CASE WHEN week_start=? THEN weekly_steps ELSE NULL END AS steps FROM stride_group_members WHERE group_id=? ORDER BY steps DESC, alias ASC',
          [utcWeekStart(),groupID]);
        board=rows.map(r=>({alias:r.alias,steps:r.steps===null?null:Number(r.steps)}));
      }
    }
    const groups=await listGroups(conn,account);
    await conn.commit();
    return {groups,inviteCode:invitation,board};
  }catch(e){await conn.rollback();throw e}finally{conn.release()}
}
