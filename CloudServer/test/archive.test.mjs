import {test} from 'node:test';
import assert from 'node:assert/strict';
import {emptyArchive,validateArchive,mergeArchives} from '../src/archive.mjs';
const a='11111111-1111-4111-8111-111111111111',b='22222222-2222-4222-8222-222222222222',d='33333333-3333-4333-8333-333333333333';
const workout=id=>({id,startedAt:100,endedAt:200,duration:100,steps:120,distanceMeters:90,segments:[],kind:'walk'});
const day=(id,steps,observedAt)=>({deviceID:id,date:100,steps,observedAt,distanceMeters:null,floors:null});
test('restores and merges activity from two devices without duplicates',()=>{
 const merged=mergeArchives({...emptyArchive(),workouts:[workout(a)]},{...emptyArchive(),workouts:[workout(a),workout(b)]});
 assert.equal(merged.workouts.length,2);
});
test('deletion always wins, including stale case variants',()=>{
 const merged=mergeArchives({...emptyArchive(),deletedWorkoutIDs:[a.toUpperCase()]},{...emptyArchive(),workouts:[workout(a)]});
 assert.equal(merged.workouts.length,0);assert.deepEqual(merged.deletedWorkoutIDs,[a]);
});
test('keeps the newest reading for each day and device',()=>{
 const merged=mergeArchives({...emptyArchive(),days:[day(a,800,10),day(b,200,15)]},{...emptyArchive(),days:[day(a,1200,20)]});
 assert.equal(merged.days.length,2);assert.equal(merged.days.find(x=>x.deviceID===a).steps,1200);
});
test('rejects invalid coordinates and malformed archive',()=>{
 assert.throws(()=>validateArchive({workouts:[],days:[]}));
 const w=workout(a);w.segments=[{id:d,points:[{latitude:200,longitude:0,timestamp:100}]}];
 assert.throws(()=>validateArchive({...emptyArchive(),workouts:[w]}));
});
test('does not retain unrecognized private fields',()=>{
 const merged=mergeArchives(emptyArchive(),{...emptyArchive(),workouts:[{...workout(a),extra:'not accepted'}]});
 assert.equal(merged.workouts[0].extra,undefined);
});
