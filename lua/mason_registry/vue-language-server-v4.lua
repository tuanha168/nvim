return {
  name = "vue-language-server-v4",
  description = "Vue language server 4 alpha for TypeScript 7",
  homepage = "https://github.com/vuejs/language-tools",
  licenses = { "MIT" },
  languages = { "Vue" },
  categories = { "LSP" },
  source = { id = "pkg:npm/%40vue/language-server@4.0.0-alpha.19" },
  bin = { ["vue-language-server-v4"] = "npm:vue-language-server" },
}
