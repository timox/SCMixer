import { z } from 'zod';

const id = z.string().min(1);
export const LANE_LIMITS = Object.freeze({
  minBands: 2, maxBands: 6, maxDepth: 2, minDestinations: 1,
  sumRequired: true, cyclesAllowed: false,
});
const base = {id, bypass:z.boolean()};
export const LaneDestination = z.discriminatedUnion('kind', [
  z.strictObject({kind:z.literal('lane'), laneId:id, levelDb:z.number(), mute:z.boolean()}),
  z.strictObject({kind:z.literal('physical'), firstChannel:z.union([1,3,5,7].map(n => z.literal(n))), width:z.literal(2)}),
]);

const splitter = z.strictObject({...base, type:z.literal('splitter'), get bands() { return z.array(band).min(LANE_LIMITS.minBands).max(LANE_LIMITS.maxBands); }});
const band = z.strictObject({id, fromHz:z.number().min(0), toHz:z.number().positive(),
  get steps() { return z.array(LaneStep); }, get splitter() { return splitter.optional(); }});
export const LaneStep = z.discriminatedUnion('type', [
  z.strictObject({...base, type:z.literal('processing'), stage:id, model:id, variantId:id.optional(),
    settings:z.record(z.string(),z.json())}),
  z.strictObject({...base, type:z.literal('vst3'), plugin:z.strictObject({classId:id,path:id,name:id})}),
  splitter,
  z.strictObject({...base, type:z.literal('sum'), splitterId:id}),
  z.strictObject({...base, type:z.literal('selector'), pointB:id}),
]);
const common = {id, name:id, revision:z.number().int().min(1), steps:z.array(LaneStep),
  destinations:z.array(LaneDestination).min(LANE_LIMITS.minDestinations)};
export const Lane = z.discriminatedUnion('kind', [
  z.strictObject({...common, kind:z.literal('source'), sourceId:id}),
  z.strictObject({...common, kind:z.literal('bus')}),
  z.strictObject({...common, kind:z.literal('output'), outputId:z.enum(['master','cue'])}),
]);

export const Lanes = z.array(Lane).superRefine((lanes, ctx) => {
  const identities = new Set(), owners = new Set();
  function unique(value, path) {
    if (identities.has(value)) ctx.addIssue({code:'custom',path,message:'Identifiant de couloir, étape ou bande dupliqué.'});
    identities.add(value);
  }
  function visit(step, depth, path) {
    unique(step.id,[...path,'id']);
    if(step.type !== 'splitter') return;
    if(depth >= LANE_LIMITS.maxDepth) ctx.addIssue({code:'custom',path,message:'Deux niveaux de découpage au maximum.'});
    step.bands.forEach((b,i) => {
      const prefix = [...path,'bands',i];
      unique(b.id,[...prefix,'id']);
      if(b.fromHz >= b.toHz) ctx.addIssue({code:'custom',path:prefix,message:'Intervalle de bande invalide.'});
      b.steps.forEach((s,j) => visit(s,depth+1,[...prefix,'steps',j]));
      if(b.splitter) visit(b.splitter,depth+1,[...prefix,'splitter']);
    });
  }
  lanes.forEach((lane,i) => {
    unique(lane.id,[i,'id']);
    if(lane.kind !== 'bus') {
      const owner = lane.kind + ':' + (lane.sourceId ?? lane.outputId);
      if(owners.has(owner)) ctx.addIssue({code:'custom',path:[i],message:'Couloir de source ou de sortie dupliqué.'});
      owners.add(owner);
    }
    lane.steps.forEach((s,j) => visit(s,0,[i,'steps',j]));
    for(const [j,dest] of lane.destinations.entries()) {
      if((lane.kind === 'output') !== (dest.kind === 'physical') ||
        (dest.kind === 'lane' && !lanes.some(l => l.id === dest.laneId && l.kind !== 'source')))
        ctx.addIssue({code:'custom',path:[i,'destinations',j],message:'Destination incompatible.'});
    }
  });
});
