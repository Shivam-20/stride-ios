import test from 'node:test';
import assert from 'node:assert/strict';
import {utcWeekStart,validateGroupCommand,requiresPremium} from '../src/groups.mjs';
const now=new Date('2026-12-29T10:00:00Z');
const id='12345678-1234-1234-1234-123456789012';
test('week starts Monday UTC even across year boundaries',()=>{
  assert.equal(utcWeekStart(now),'2026-12-28');
  assert.equal(utcWeekStart(new Date('2027-01-03T23:59:59Z')),'2026-12-28');
  assert.equal(utcWeekStart(new Date('2027-01-04T00:00:00Z')),'2027-01-04');
});
test('publication requires consent, exact current week and bounded integer total',()=>{
  const base={action:'publish',groupID:id,steps:10000,weekStart:'2026-12-28',confirmShare:true};
  assert.deepEqual(validateGroupCommand({...base,route:[1,2]},now),{action:'publish',groupID:id,steps:10000,weekStart:'2026-12-28'});
  for(const delta of [{confirmShare:false},{steps:-1},{steps:10.2},{steps:1000001},{weekStart:'2026-12-21'},{groupID:'bad'}])assert.throws(()=>validateGroupCommand({...base,...delta},now));
});
test('normalizes invitation and bounds labels, excludes private extras',()=>{
  assert.deepEqual(validateGroupCommand({action:'join',inviteCode:' AABBCCDDEEFF001122334455 ',alias:' Walker ',email:'private'},now),{action:'join',inviteCode:'aabbccddeeff001122334455',alias:'Walker'});
  assert.throws(()=>validateGroupCommand({action:'join',inviteCode:'guess',alias:'Walker'},now));
  assert.throws(()=>validateGroupCommand({action:'create',name:'x'.repeat(61),alias:'x'},now));
});
test('entitlement is required for collaboration but never for leaving/withdrawing',()=>{
  for(const action of ['create','join','board','publish','invite'])assert.equal(requiresPremium(action),true);
  for(const action of ['list','clear','leave'])assert.equal(requiresPremium(action),false);
});

import {executeGroupCommand} from '../src/groups.mjs';
// Stub SQL checks to cover the non-member and withdrawal paths; actual MySQL
// transaction and foreign-key behavior still requires a staging integration test.
function scriptedPool(steps){
  const calls=[];let committed=false,rolledBack=false;
  const conn={
    async beginTransaction(){},
    async execute(sql,params){
      calls.push({sql,params});
      const step=steps.shift();
      assert.ok(step,'Unexpected SQL: '+sql);
      assert.ok(sql.startsWith(step.prefix),sql);
      if(step.params)assert.deepEqual(params,step.params);
      return [step.rows];
    },
    async commit(){committed=true},
    async rollback(){rolledBack=true},
    release(){}
  };
  return {getConnection:async()=>conn,calls,state:()=>({committed,rolledBack,remaining:steps.length})};
}
test('non-members cannot read private boards',async()=>{
  const pool=scriptedPool([
    {prefix:'SELECT deleting',rows:[{deleting:false}]},
    {prefix:'SELECT id,owner_id',rows:[{id,owner_id:'someone-else'}]},
    {prefix:'SELECT alias',rows:[]}
  ]);
  await assert.rejects(executeGroupCommand(pool,'account',{action:'board',groupID:id}),e=>e.status===404);
  assert.deepEqual(pool.state(),{committed:false,rolledBack:true,remaining:0});
});
test('withdrawal clears only the requesting member total and returns no board',async()=>{
  const pool=scriptedPool([
    {prefix:'SELECT deleting',rows:[{deleting:false}]},
    {prefix:'SELECT id,owner_id',rows:[{id,owner_id:'someone-else'}]},
    {prefix:'SELECT alias',rows:[{alias:'Walker'}]},
    {prefix:'UPDATE stride_group_members SET weekly_steps=NULL',params:[id,'account'],rows:{}},
    {prefix:'SELECT g.id',rows:[{id,name:'Walkers',owned:0,alias:'Walker'}]}
  ]);
  const result=await executeGroupCommand(pool,'account',{action:'clear',groupID:id});
  assert.equal(result.board,undefined);
  assert.deepEqual(result.groups,[{id,name:'Walkers',owned:false,alias:'Walker'}]);
  assert.deepEqual(pool.state(),{committed:true,rolledBack:false,remaining:0});
});
