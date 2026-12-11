local project = require('modules.language.lsp.vue_project')

return {
    root_dir = project.root_dir('tsc'),
    reuse_client = project.reuse_client,
    cmd = project.command('typescript', 'tsc', { '--lsp', '--stdio' }),
    filetypes = require('modules.language.lsp.servers.vtsls').filetypes,
    init_options = { runExternalCode = true },
    on_init = function(ts)
        project.configure_restart(ts)
        project.use_vue_document_symbols(ts)
        local root = project.normalize(ts.root_dir)
        for _, vue in ipairs(vim.lsp.get_clients({ name = 'vue_ls_v4' })) do
            if
                vue.typescript_client_id
                and vue.typescript_client_id ~= ts.id
                and project.normalize(vue.root_dir) == root
            then
                -- Vue caches the owner of each open file. didClose/didOpen
                -- drops that cache and resends unsaved text to the same Vue LS.
                for _, bufnr in ipairs(vim.tbl_keys(vue.attached_buffers)) do
                    vim.lsp.buf_detach_client(bufnr, vue.id)
                    vim.lsp.buf_attach_client(bufnr, vue.id)
                end
            end
        end
    end,
}
