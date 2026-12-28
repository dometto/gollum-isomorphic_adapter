require "js"
require "json"

# Skeleton Gollum::Git layer over isomorphic-git (via js/core.js + browser.js or node.js).
# Reads are sketched; writes raise NotImplementedError.
module Gollum
  module Git
    class NoSuchShaFound < StandardError; end

    def self.bridge(name, *args)
      JSON.parse(JS.global[:gitBridge].call(name, *args).await.to_s)
    end

    def self.todo(what) = raise(NotImplementedError, "isomorphic_adapter: #{what}")
    
    def self.global_default_branch = "main"
    def self.default_ref_for_repo(repo) = repo.head&.name || global_default_branch

    class Actor
      attr_accessor :name, :email, :time

      def initialize(name, email, time = nil)
        @name, @email, @time = name, email, time
      end

      def self.default_actor = new("Gollum", "gollum@localhost")
      def to_h = { name: name, email: email, time: time }.compact
      def output(t) = "#{name} <#{email}> #{t.to_i} #{t.strftime('%z')}"
    end

    class Blob
      attr_reader :id, :name, :mode

      def initialize(repo, id, name: nil, mode: 0o100644)
        @repo, @id, @name, @mode = repo, id, name, mode
      end

      def self.create(repo, options) = new(repo, options[:id], name: options[:name], mode: options[:mode])
      def data
        @data ||= Base64.strict_decode64(
          Gollum::Git.bridge(:blob, @repo.path, id)
        )
      end
      def size = data.bytesize
      def is_symlink = mode == 0o120000
      def symlink_target(_base = nil) = Gollum::Git.todo("Blob#symlink_target")
      def mime_type = Gollum::Git.todo("Blob#mime_type")
    end

    class Tree
      attr_reader :id

      def initialize(repo, id)
        @repo, @id = repo, id
      end

      def entries
        @entries ||= Gollum::Git.bridge(:tree, @repo.path, id)
      end

      def keys = entries.map { |e| e["path"] }
      def [](i) = wrap(entries[i])
      def blobs = entries.select { |e| e["type"] == "blob" }.map { |e| wrap(e) }

      def /(file)
        head, rest = file.split("/", 2)
        child = wrap(entries.find { |e| e["path"] == head })
        return child unless rest
        child / rest if child.is_a?(Tree)
      end

      def find_blob(&block)
        return nil unless block_given?
        blob = blobs.find {|blob| yield blob.name }
        blob
      end

      # All blobs below this tree, as [path, entry] pairs
      def walk_blobs(prefix = "", &block)
        entries.each do |e|
          path = "#{prefix}#{e['path']}"
          case e["type"]
          when "tree" then Tree.new(@repo, e["oid"]).walk_blobs("#{path}/", &block)
          when "blob" then block.call(path, e)
          end
        end
      end

      private

      def wrap(e)
        case e && e["type"]
        when "tree" then Tree.new(@repo, e["oid"])
        when "blob" then Blob.new(@repo, e["oid"], name: e["path"], mode: e["mode"].to_i(8))
        end
      end
    end

    class Commit
      attr_reader :id, :message, :author, :authored_date, :parent_ids
      alias sha id
      alias to_s id

      def initialize(repo, data)
        c = data["commit"]
        a = c["author"]
        @repo, @id = repo, data["oid"]
        @message, @tree_id, @parent_ids = c["message"], c["tree"], c["parent"]
        # timezoneOffset is in minutes, sign inverted
        @authored_date = Time.at(a["timestamp"], in: -a["timezoneOffset"] * 60)
        @author = Actor.new(a["name"], a["email"], @authored_date)
      end

      def tree = Tree.new(@repo, @tree_id)
      def stats = Gollum::Git.todo("Commit#stats")
    end

    class Ref
      attr_reader :name, :commit

      def initialize(name, commit)
        @name, @commit = name, commit
      end
    end

    class Git
      def initialize(repo)
        @repo = repo
      end

      # Prefixes the repo path to every bridge call
      def call(name, *args) = Gollum::Git.bridge(name, @repo.path, *args)
      private :call

      def exist? = ref_to_sha("HEAD") != nil

      def ref_to_sha(ref)
        call(:resolve, ref || "HEAD")
      rescue JS::Error
        nil
      end

      def sha_or_commit_from_ref(ref, kind = nil)
        sha = ref_to_sha(ref)
        return sha unless sha && kind == :commit
        lookup(sha)
      end
      alias sha_from_ref sha_or_commit_from_ref

      def commit_from_ref(ref) = sha_or_commit_from_ref(ref, :commit)

      # Commits only
      def lookup(id)
        Commit.new(@repo, call(:commit, id))
      rescue JS::Error
        raise NoSuchShaFound, id
      end

      # TODO: follow renames; avoid loading the whole history
      def log(ref = "HEAD", path = nil, options = {})
        sha = ref_to_sha(ref) or return []
        commits = call(:log, sha).map { |d| Commit.new(@repo, d) }
        commits = commits.select { |c| touches?(c, path) } if path
        commits = commits.drop(options[:skip] || 0)
        max = options.fetch(:max_count, 10)
        max && max > 0 ? commits.first(max) : commits
      end

      def versions_for_path(path = nil, ref = nil, options = {}) = log(ref, path, options)

      def ls_files(query, options = {})
        files(options).map(&:first).select { |p| File.basename(p).match?(/#{query}/) }
      end

      def grep(query, options = {})
        files(options).filter_map do |path, entry|
          data = Blob.new(@repo, entry["oid"]).data
          text = data.include?("\0") ? nil : data.force_encoding(options.fetch(:encoding, "utf-8")).scrub
          yield(path, text)
        end
      end

      def cat_file(_options, sha) = Blob.new(@repo, sha).data

      %i[checkout pull push revert_commit revert_path rm].each do |m|
        define_method(m) { |*, **| Gollum::Git.todo("Git##{m}") }
      end

      private

      def files(options)
        tree = lookup(ref_to_sha(options[:ref])).tree
        prefix = options[:path] ? "#{options[:path].chomp('/')}/" : ""
        tree = tree / options[:path].chomp("/") if options[:path]
        found = []
        tree&.walk_blobs(prefix) { |path, entry| found << [path, entry] }
        found
      end

      def touches?(commit, path)
        parent = commit.parent_ids.first
        before = parent && (lookup(parent).tree / path)&.id
        (commit.tree / path)&.id != before
      end
    end

    class Repo
      attr_reader :path, :git

      def initialize(path, _options = {})
        @path = path
        @git = Git.new(self)
      end

      # Extra to the other adapters: fetch a remote repo into the browser
      def self.clone(url, path, proxy: "https://cors.isomorphic-git.org")
        Gollum::Git.bridge(:clone, url, path, proxy)
        new(path)
      end

      def self.init(_path) = Gollum::Git.todo("Repo.init")
      def self.init_bare(_path) = Gollum::Git.todo("Repo.init_bare")

      def bare = false
      def head = heads.find { |r| r.commit.id == git.ref_to_sha("HEAD") }
      def commit(ref) = git.commit_from_ref(ref)
      def log(ref = "HEAD", path = nil, options = {}) = git.log(ref, path, options)
      def lstree(sha, _options = {})
        out = []
        git.lookup(sha).tree.walk_blobs do |p, e|
          out << { sha: e["oid"], path: p, type: "blob", mode: e["mode"] }
        end
        out
      end

      def heads
        Gollum::Git.bridge(:branches, path).map { |n| Ref.new(n, commit(n)) }
      end

      def commits(ref = "HEAD", max_count = 10, skip = 0)
        git.log(ref, nil, max_count: max_count, skip: skip)
      end

      def find_branch(search_list)
        branches = Gollum::Git.bridge(:branches, path)
        Array(search_list).map(&:to_s).find { |name| branches.include?(name) }
      end

      def index = @index ||= Index.new(self)
      def config = Gollum::Git.todo("Repo#config")
      def diff(*) = Gollum::Git.todo("Repo#diff")
      def files(*) = Gollum::Git.todo("Repo#files")
      def update_ref(*) = Gollum::Git.todo("Repo#update_ref")
    end

    class Index
      def initialize(repo)
        @repo = repo
      end

      %i[add delete commit tree read_tree current_tree].each do |m|
        define_method(m) { |*, **| Gollum::Git.todo("Index##{m}") }
      end
    end
  end
end
