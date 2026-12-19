// 模拟严格的 Trusted Types 页面，所有图标均须通过 DOM 节点创建。
module.exports = function supportButtonDOM(document) {
  const createHost = document.createElement;
  let button;
  document.createElement = name => {
    if (name === 'style') return {};
    if (name === 'button') return button;
    const host = createHost();
    const root = host.attachShadow();
    host.attachShadow = () => root;
    Object.defineProperty(root, 'innerHTML', {set() { throw new TypeError('TrustedHTML required'); }});
    button = root.querySelector('button');
    button.append = icon => { button.icon = icon; };
    root.append = (style, control) => {
      if (!style.textContent || control !== button || !button.icon) throw Error('incomplete button');
    };
    return host;
  };
  document.createElementNS = (namespace, name) => {
    if (namespace !== 'http://www.w3.org/2000/svg') throw Error('invalid SVG');
    return {name, attributes: {}, setAttribute(key, value) { this.attributes[key] = value; },
      append(...children) { this.children = children; }};
  };
};
