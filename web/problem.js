'use strict';
// Something to tell the caller, with the field at fault if there is one

class Problem extends Error {
  constructor(status, message, field = '') {
    super(message);
    this.status = status;
    this.field = field;
  }
}

module.exports = { Problem };
