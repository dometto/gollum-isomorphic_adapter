// require() this before starting the Ruby VM. No CORS proxy needed.
const fs = require('node:fs');
const git = require('isomorphic-git');
const http = require('isomorphic-git/http/node');
const createGitBridge = require('./core.js');

module.exports = globalThis.gitBridge =
  createGitBridge({ git, fs, http, proxy: false });
