export const disableHotkeys = () => {
  window.addEventListener('keydown', (e: KeyboardEvent) => {
    if (
      // disable nativ search
      e.key === 'F3' ||
      (e.key === 'f' && e.ctrlKey) ||
      e.key === 'F5' || // disable page reload
      (e.key === 'r' && e.ctrlKey)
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
