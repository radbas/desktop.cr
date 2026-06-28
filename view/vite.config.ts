import { defineConfig } from 'vite';

export default defineConfig({
  build: {
    cssCodeSplit: false,
    rollupOptions: {
      output: {
        codeSplitting: false,
        entryFileNames: 'app.js',
        assetFileNames: () => {
          return '[name][extname]';
        },
      },
    },
  },
  plugins: [
    {
      name: 'vite-plugin-html',
      apply: 'build',
      transformIndexHtml: {
        order: 'post',
        handler: () => {
          return [
            {
              tag: 'script',
              children: `
               __call('fs/load_file', 'app.js').then((file) => {
                  const url = URL.createObjectURL(new Blob([file.data], {
                    type: file.type
                  }));
                  import(url).then(() => URL.revokeObjectURL(url));
                });
              `,
              injectTo: 'head',
            },
          ];
        },
      },
    },
  ],
});
