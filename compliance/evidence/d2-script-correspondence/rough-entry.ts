import rough from './src/rough';
(globalThis as typeof globalThis & {rough: typeof rough}).rough = rough;
