import helper from './helper.cjs';
export const test = function Run() { return helper; };
export async function lazy() { return import('./lazy.js'); }
