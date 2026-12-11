local M = {}

local function package_path(root, name)
    return vim.fs.find('node_modules/' .. name .. '/package.json', {
        path = root,
        upward = true,
        type = 'file',
    })[1]
end

local function manifest(path)
    if path then
        local ok, data = pcall(function()
            return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
        end)
        if ok and type(data) == 'table' then
            return data
        end
    end
end

local function valid_identifiers(value, prerelease)
    if value then
        for id in vim.gsplit(value, '.', { plain = true }) do
            if
                not id:match('^[%w-]+$') or (prerelease and id:match('^0%d+$'))
            then
                return false
            end
        end
    end
    return true
end

local function package_version(pkg)
    local raw = pkg and pkg.version
    if type(raw) == 'string' then
        local ok, version = pcall(vim.version.parse, raw)
        -- Neovim's parser coerces partial versions and accepts arbitrary suffixes.
        if
            ok
            and version
            and tostring(version) == raw
            and valid_identifiers(version.prerelease, true)
            and valid_identifiers(version.build)
        then
            return version
        end
    end
end

local function uses_native_ts(root)
    local project = root and manifest(root .. '/package.json')
    -- A sibling workspace can hoist these packages without opting us in.
    if
        not project
        or not (
            (project.devDependencies or {})['@vue/content-mapper']
            or (project.dependencies or {})['@vue/content-mapper']
        )
    then
        return false
    end
    local ts_ver = package_version(manifest(package_path(root, 'typescript')))
    local vue_ver =
        package_version(manifest(package_path(root, '@vue/language-server')))
    local mapper = manifest(package_path(root, '@vue/content-mapper'))
    return ts_ver ~= nil
        and vim.version.ge(ts_ver, '7.1.0-0')
        and vue_ver ~= nil
        and vue_ver.major == 4
        and mapper ~= nil
        and mapper.name == '@vue/content-mapper'
        and package_version(mapper) ~= nil
end

function M.normalize(root)
    if not root then
        return nil
    end
    local path = vim.fs.normalize(root, { expand_env = false }):gsub('/$', '')
    return vim.fn.has('win32') == 1 and path:lower() or path
end

function M.reuse_client(client, config)
    return client.name == config.name
        and not client:is_stopped()
        and config.root_dir ~= nil
        and M.normalize(client.root_dir) == M.normalize(config.root_dir)
end

function M.configure_restart(client)
    -- Neovim 0.12.5 omits config.reuse_client when :lsp restart calls lsp.start.
    function client:_restart(force)
        self._handle_restart = function()
            local buffers = vim.tbl_keys(self.attached_buffers)
            vim.schedule(function()
                for _, bufnr in ipairs(buffers) do
                    if vim.api.nvim_buf_is_loaded(bufnr) then
                        vim.lsp.start(self.config, {
                            bufnr = bufnr,
                            reuse_client = self.config.reuse_client,
                        })
                    end
                end
            end)
        end
        self:stop(force)
    end
end

function M.use_vue_document_symbols(client)
    local supports_method = client.supports_method
    client.supports_method = function(self, method, bufnr)
        -- Both TS services return empty SFC outlines. Dropbar uses the first
        -- provider, so leave Vue buffers' document symbols to their Vue LS.
        if
            method == 'textDocument/documentSymbol'
            and bufnr
            and vim.bo[bufnr].filetype == 'vue'
        then
            return false
        end
        return supports_method(self, method, bufnr)
    end
end

local function deno_owns_buffer(bufnr, root)
    local deno =
        vim.fs.root(bufnr, { { 'deno.json', 'deno.jsonc', 'deno.lock' } })
    return deno ~= nil and vim.fs.relpath(root, deno) ~= nil
end

function M.root_dir(name, legacy_root)
    return function(bufnr, on_dir)
        local selected = false
        local function reconcile(root)
            local expected = M.normalize(root)
            local clients = vim.lsp.get_clients({
                name = name,
                bufnr = bufnr,
                _uninitialized = true,
            })
            for _, client in ipairs(clients) do
                if not selected or M.normalize(client.root_dir) ~= expected then
                    vim.lsp.buf_detach_client(bufnr, client.id)
                    if
                        not next(client.attached_buffers)
                        and not client:is_stopped()
                    then
                        client:stop()
                    end
                end
            end
        end
        local function select_root(dir)
            selected = true
            reconcile(dir)
            on_dir(dir)
        end

        local root = vim.fs.root(bufnr, 'package.json')
        if uses_native_ts(root) then
            if
                not legacy_root
                and (name ~= 'tsc' or not deno_owns_buffer(bufnr, root))
            then
                return select_root(
                    vim.fs.normalize(
                        assert(vim.uv.fs_realpath(root)),
                        { expand_env = false }
                    )
                )
            end
        elseif legacy_root then
            legacy_root(bufnr, select_root, root)
        end
        -- A resolver can opt out without calling on_dir (for example, vtsls in Deno).
        if not selected then
            reconcile(nil)
        end
    end
end

function M.command(package_name, bin, args)
    return function(dispatchers, config)
        local path = assert(package_path(config.root_dir, package_name))
        config.package_json = assert(vim.uv.fs_realpath(path))
        local entry = manifest(config.package_json).bin[bin]
        local cmd = {
            'node',
            vim.fs.joinpath(vim.fs.dirname(config.package_json), entry),
        }
        return vim.lsp.rpc.start(vim.list_extend(cmd, args), dispatchers, {
            cwd = config.root_dir,
        })
    end
end

return M
