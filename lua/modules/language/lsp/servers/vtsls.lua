local vue_language_server_path = vim.fn.stdpath('data')
    .. '/mason/packages/vue-language-server'
local project = require('modules.language.lsp.vue_project')

return {
    root_dir = project.root_dir('vtsls', vim.lsp.config.vtsls.root_dir),
    on_init = project.use_vue_document_symbols,
    capabilities = {
        textDocument = { codeAction = { disabledSupport = false } },
    },
    filetypes = {
        'javascript',
        'javascriptreact',
        'javascript.jsx',
        'typescript',
        'typescriptreact',
        'typescript.tsx',
        'vue',
    },

    commands = {
        ['editor.action.rename'] = function(command, ctx)
            local client = vim.lsp.get_client_by_id(ctx.client_id)
            local target = command.arguments[1]
            local location = {
                uri = target[1],
                range = { start = target[2], ['end'] = target[2] },
            }
            if
                vim.lsp.util.show_document(
                    location,
                    client.offset_encoding,
                    { focus = true }
                )
            then
                vim.lsp.buf.rename()
            end
        end,
    },

    settings = {
        typescript = {
            locale = 'zh-CN',
        },
        vtsls = {
            autoUseWorkspaceTsdk = false,
            typescript = {
                globalTsdk = vue_language_server_path
                    .. '/node_modules/typescript/lib',
            },
            tsserver = {
                globalPlugins = {
                    {
                        name = '@vue/typescript-plugin',
                        location = vue_language_server_path
                            .. '/node_modules/@vue/language-server',
                        languages = { 'vue' },
                        configNamespace = 'typescript',
                        enableForWorkspaceTypeScriptVersions = true,
                    },
                },
            },
        },
    },
}
