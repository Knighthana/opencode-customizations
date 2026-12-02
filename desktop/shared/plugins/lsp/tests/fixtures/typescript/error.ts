import { doStuff } from "./module1.js"

// The return type of doStuff() is boolean, so this is a deliberate type error.
export const wrong: number = doStuff()
