const UUID = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
const finite = value => typeof value === 'number' && Number.isFinite(value);
const nonnegative = value => finite(value) && value >= 0;
const count = value => Number.isSafeInteger(value) && value >= 0;
const optional = (value, predicate) => value == null || predicate(value);
const uuid = value => typeof value === 'string' && UUID.test(value);
const assert = (condition, message) => { if (!condition) throw new TypeError(message); };

export const emptyArchive = () => ({ workouts: [], deletedWorkoutIDs: [], days: [] });

// Validate data and construct only the accepted fields, never arbitrary client objects.
export function validateArchive(value) {
  assert(value && Array.isArray(value.workouts) && Array.isArray(value.deletedWorkoutIDs) && Array.isArray(value.days), 'Invalid archive');
  assert(value.workouts.length <= 10000 && value.days.length <= 50000 && value.deletedWorkoutIDs.length <= 50000, 'Archive limit exceeded');
  let totalPoints = 0;
  const workouts = value.workouts.map(w => {
    assert(w && uuid(w.id) && finite(w.startedAt) && finite(w.endedAt) && w.endedAt >= w.startedAt &&
      nonnegative(w.duration) && optional(w.steps, count) && nonnegative(w.distanceMeters) &&
      optional(w.kind, k => k === 'walk' || k === 'run') && Array.isArray(w.segments), 'Invalid workout');
    const segments = w.segments.map(s => {
      assert(s && uuid(s.id) && Array.isArray(s.points), 'Invalid route segment');
      totalPoints += s.points.length;
      assert(totalPoints <= 200000, 'Route archive too large');
      const points = s.points.map(p => {
        assert(p && finite(p.latitude) && Math.abs(p.latitude) <= 90 && finite(p.longitude) &&
          Math.abs(p.longitude) <= 180 && finite(p.timestamp) && optional(p.altitudeMeters, finite), 'Invalid GPS point');
        return { latitude:p.latitude, longitude:p.longitude, timestamp:p.timestamp, altitudeMeters:p.altitudeMeters ?? null };
      });
      return { id:s.id, points };
    });
    return {id:w.id, startedAt:w.startedAt, endedAt:w.endedAt, duration:w.duration, steps:w.steps??null,
      distanceMeters:w.distanceMeters, segments, kind:w.kind??null};
  });
  const deletedWorkoutIDs = value.deletedWorkoutIDs.map(id => { assert(uuid(id),'Invalid tombstone'); return id.toLowerCase(); });
  const days = value.days.map(d => {
    assert(d && uuid(d.deviceID) && finite(d.date) && finite(d.observedAt) && count(d.steps) &&
      optional(d.distanceMeters, nonnegative) && optional(d.floors,count), 'Invalid daily summary');
    return {deviceID:d.deviceID, date:d.date, steps:d.steps, observedAt:d.observedAt,
      distanceMeters:d.distanceMeters??null, floors:d.floors??null};
  });
  return {workouts, deletedWorkoutIDs, days};
}

export function mergeArchives(existing, incoming) {
  const a=validateArchive(existing), b=validateArchive(incoming);
  const deleted=new Set([...a.deletedWorkoutIDs,...b.deletedWorkoutIDs]);
  const workouts=new Map();
  // Saved sessions are immutable; a previously accepted record wins an ID collision.
  for(const w of [...b.workouts,...a.workouts]) {
    const id=w.id.toLowerCase();
    if(!deleted.has(id)) workouts.set(id,w);
  }
  const days=new Map();
  for(const entry of [...b.days,...a.days]) {
    const key=entry.deviceID.toLowerCase()+':'+entry.date;
    const prior=days.get(key);
    if(!prior || entry.observedAt>=prior.observedAt) days.set(key,entry);
  }
  const merged={workouts:[...workouts.values()].sort((x,y)=>y.startedAt-x.startedAt),
    deletedWorkoutIDs:[...deleted], days:[...days.values()].sort((x,y)=>y.date-x.date)};
  return validateArchive(merged);
}
