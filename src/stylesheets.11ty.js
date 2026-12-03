const { bundles, filename, stylesheet } = require('../config/stylesheets');

module.exports = class {
  data() {
    return {
      stylesheetPages: Object.keys(bundles),
      pagination: { data: 'stylesheetPages', size: 1, alias: 'stylesheetPage' },
      permalink: ({ stylesheetPage }) => filename(stylesheetPage),
      eleventyExcludeFromCollections: true,
    };
  }

  render({ stylesheetPage }) {
    return stylesheet(stylesheetPage);
  }
};
