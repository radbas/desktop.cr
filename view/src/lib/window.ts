export const disableHotkeys = () => {
  window.addEventListener('keydown', (e: KeyboardEvent) => {
    if (
      e.key.startsWith('F') // no function keys
      || (e.key === 'f' && e.ctrlKey)
      || (e.key === 'r' && e.ctrlKey)
    ) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  });
};

export const disableContextMenu = () => {
  window.addEventListener('contextmenu', (e) => {
    e.preventDefault();
    e.stopPropagation();
  });
};
