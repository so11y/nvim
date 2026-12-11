local project = require('modules.language.lsp.vue_project')

local function open_session(ts)
    local session = { client = ts }
    local _, id = ts:request(
        'custom/initializeAPISession',
        vim.empty_dict(),
        function(err, result)
            session.err, session.result = err, result
        end,
        next(ts.attached_buffers)
    )
    session.request_id = id
    return session
end

local function api_connection(_, _, ctx)
    local vue = vim.lsp.get_client_by_id(ctx.client_id)
    local root = project.normalize(vue.root_dir)
    local thread = coroutine.running()
    local deadline = vim.uv.now() + 10000
    local session
    local function resume()
        assert(coroutine.resume(thread))
    end
    -- Vue asks again if its pipe breaks. Resolve the live TS client each time,
    -- even when a different project is current or a restart is still underway.
    repeat
        if not session or session.client:is_stopped() then
            session = nil
            for _, ts in ipairs(vim.lsp.get_clients({ name = 'tsc' })) do
                if
                    not ts:is_stopped()
                    and project.normalize(ts.root_dir) == root
                then
                    session = open_session(ts)
                    break
                end
            end
        elseif session.err then
            return nil, session.err
        elseif
            type(session.result) == 'table'
            and type(session.result.pipe) == 'string'
        then
            vue.typescript_client_id = session.client.id
            return {
                pipe = session.result.pipe,
                packageJsonPath = session.client.config.package_json,
            }
        end
        vim.defer_fn(resume, 25)
        coroutine.yield()
    until vim.uv.now() >= deadline or vue:is_stopped()
    if session and session.request_id and not session.client:is_stopped() then
        session.client:cancel_request(session.request_id)
    end
    return nil,
        vim.lsp.rpc_response_error(
            vim.lsp.protocol.ErrorCodes.InternalError,
            'TypeScript API session unavailable for ' .. root
        )
end

return {
    root_dir = project.root_dir('vue_ls_v4'),
    reuse_client = project.reuse_client,
    cmd = project.command(
        '@vue/language-server',
        'vue-language-server',
        { '--stdio' }
    ),
    filetypes = { 'vue' },
    on_init = project.configure_restart,
    settings = vim.tbl_extend(
        'force',
        require('modules.language.lsp.servers.vue_ls').settings,
        { vue = { hover = { rich = true } } }
    ),
    handlers = { ['vue/typescriptApiConnection'] = api_connection },
}
