// Platform-independent bridge. Every call resolves to a JSON string.
(() => {
  const createGitBridge = ({ git, fs, http, proxy = true }) => {
    const json = async (p) => JSON.stringify(await p);
    const base64 = (bytes) => {
      let s = '';
      for (let i = 0; i < bytes.length; i += 0x8000)
        s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
      return btoa(s);
    };
    // Working tree (has .git) or bare repo
    const repo = async (path) => {
      try {
        await fs.promises.stat(`${path}/.git`);
        return { fs, dir: path };
      } catch {
        return { fs, gitdir: path };
      }
    };
    const on = async (path, fn) => fn(await repo(path));

    return {
      clone: (url, dir, corsProxy) => json(
        git.clone({ fs, http, dir, url, noCheckout: true,
          corsProxy: proxy ? corsProxy : undefined }).then(() => true)),
      resolve: (path, ref) => json(on(path, (r) =>
        git.resolveRef({ ...r, ref })
          .catch(() => git.expandOid({ ...r, oid: ref })))),
      branches: (path) => json(on(path, (r) => git.listBranches(r))),
      commit: (path, oid) => json(on(path, (r) => git.readCommit({ ...r, oid }))),
      log: (path, ref) => json(on(path, (r) => git.log({ ...r, ref }))),
      tree: (path, oid) => json(on(path, async (r) =>
        (await git.readTree({ ...r, oid })).tree)),
      blob: (path, oid) => json(on(path, async (r) =>
        base64((await git.readBlob({ ...r, oid })).blob))),
    };
  };

  globalThis.createGitBridge = createGitBridge;
  if (typeof module !== 'undefined') module.exports = createGitBridge;
})();
