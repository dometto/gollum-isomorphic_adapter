// Load after LightningFS, isomorphic-git, its web http client and core.js
globalThis.gitBridge = createGitBridge({
  git, http: GitHttp, fs: new LightningFS('fs'),
});
