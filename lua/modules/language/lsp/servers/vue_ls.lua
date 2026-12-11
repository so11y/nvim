local on_init = vim.lsp.config.vue_ls.on_init
local project = require('modules.language.lsp.vue_project')

return {
    root_dir = project.root_dir('vue_ls', function(_, on_dir, root)
        on_dir(root)
    end),
    -- emmet_language_server owns abbreviation completion.
    settings = {
        emmet = { showExpandedAbbreviation = 'never' },
    },
    on_init = function(client, result)
        on_init(client, result)
        local handler = client.handlers['tsserver/request']
        client.handlers['tsserver/request'] = function(err, request, context)
            local root = client.config.root_dir
                and project.normalize(client.config.root_dir)
            local ts_client, ts_root
            for _, candidate in ipairs(vim.lsp.get_clients({ name = 'vtsls' })) do
                local candidate_root = candidate.config.root_dir
                    and project.normalize(candidate.config.root_dir)
                if
                    root
                    and candidate_root
                    and (root == candidate_root or vim.startswith(
                        root,
                        candidate_root .. '/'
                    ))
                    and (not ts_root or #candidate_root > #ts_root)
                then
                    ts_client, ts_root = candidate, candidate_root
                end
            end

            local bufnr
            if ts_client then
                for attached in pairs(client.attached_buffers) do
                    if ts_client.attached_buffers[attached] then
                        bufnr = attached
                        break
                    end
                end
            end
            bufnr = bufnr
                or next(client.attached_buffers)
                or (ts_client and next(ts_client.attached_buffers))
            if not bufnr then
                -- A late request can outlive the last buffer during a switch.
                -- A nil bufnr would let upstream pick any workspace's vtsls.
                client:notify('tsserver/response', { { request[1][1] } })
                return
            end
            -- Server requests omit bufnr. Bind them to the originating workspace
            -- before delegating protocol forwarding and startup retries upstream.
            context.bufnr = bufnr
            return handler(err, request, context)
        end
    end,
}
