// Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

// The board of the IT team, its sprints, the stand-up list and the numbers. Started by hulas.js.
// This file runs before Zammad defines `__`, and its texts are not in the translation catalog.
/* eslint-disable zammad/zammad-detect-translatable-string */
;(function () {
  'use strict'

  var App
  var kit
  var esc
  var chip

  var COLUMNS = [
    { key: 'new', label: 'New' },
    { key: 'open', label: 'In progress' },
    { key: 'pending', label: 'Waiting for staff' },
    { key: 'vendor', label: 'Vendor' },
    { key: 'closed', label: 'Solved' },
  ]
  var SIZES = [
    { value: 's', label: 'Small: under an hour' },
    { value: 'm', label: 'Medium: up to half a day' },
    { value: 'l', label: 'Large: a day or more' },
  ]
  var NO_FILTER = {
    text: '',
    owner: '',
    topic: '',
    severity: '',
    stuck: false,
    blocked: false,
    sprint: false,
  }
  var STORE = 'hulas-board-filters'
  var EMAILS = {
    pending:
      'Staff get your question by email and can answer that email. Leave it empty if you have already asked them.',
    closed: 'Staff get an email that asks if the problem is solved.',
  }
  var QUESTION =
    '<label class="hd-field"><span>What do you need from them?</span><textarea class="form-control" name="question" rows="5" maxlength="5000" placeholder="For example: please send a screenshot of the whole window."></textarea></label>'
  // A ticket that stays in one of these columns for so many days needs a look.
  var OLD = { new: 1, open: 3, pending: 5, vendor: 5 }

  function restore() {
    try {
      return $.extend({}, NO_FILTER, JSON.parse(sessionStorage.getItem(STORE)))
    } catch {
      return $.extend({}, NO_FILTER)
    }
  }

  function daysSince(iso) {
    return Math.floor((Date.now() - new Date(iso).getTime()) / 86400000)
  }

  function initials(name) {
    return name
      .split(/\s+/)
      .map(function (part) {
        return part.charAt(0)
      })
      .join('')
      .slice(0, 2)
      .toUpperCase()
  }

  function shortDate(iso) {
    return kit.bucketLabel(iso, 'day')
  }

  function link(card) {
    return '<a href="#ticket/zoom/' + card.id + '" draggable="false">' + esc(card.title) + '</a>'
  }

  function chips(card) {
    return (
      (card.severity === 'High' ? chip('High', 'high') : '') +
      (card.stuck && card.column !== 'closed' ? chip("Can't work", 'stuck') : '') +
      (card.late && card.column !== 'closed' ? chip('Overdue', 'stuck') : '') +
      (card.column === 'vendor'
        ? chip(
            card.vendor_step === 'fixed' ? 'Check the fix' : 'With vendor',
            card.vendor_step === 'fixed' ? 'new' : 'open',
          )
        : '')
    )
  }

  function cardHtml(card, sprints) {
    var days = daysSince(card.since)
    var old = days >= (OLD[card.column] || Infinity)
    var sprint = _.findWhere(sprints, { id: card.sprint })
    var movable = card.editable && card.column !== 'vendor'
    return (
      '<li class="bd-card' +
      (card.blocked ? ' is-blocked' : '') +
      '" data-id="' +
      card.id +
      '"' +
      (movable ? ' draggable="true"' : '') +
      '><div class="bd-line"><span>#' +
      esc(card.number) +
      '</span>' +
      chips(card) +
      '</div><div class="bd-title">' +
      link(card) +
      '</div><div class="bd-line">' +
      esc([card.customer, card.topic].filter(Boolean).join(', ')) +
      '</div>' +
      (card.blocked ? '<p class="bd-blocked"><b>Blocked:</b> ' + esc(card.blocked) + '</p>' : '') +
      '<div class="bd-line bd-foot">' +
      (card.owner
        ? '<span class="bd-person" title="' +
          esc(card.owner) +
          '">' +
          esc(initials(card.owner)) +
          '</span>'
        : '<span>Nobody yet</span>') +
      (card.checklist && card.checklist.total
        ? '<span title="Checklist">' +
          card.checklist.done +
          ' of ' +
          card.checklist.total +
          ' done</span>'
        : '') +
      (sprint ? '<span>' + esc(sprint.name) + '</span>' : '') +
      (card.column === 'closed'
        ? ''
        : '<span' +
          (old ? ' class="is-old"' : '') +
          ' title="Time in this column">' +
          (days ? kit.plural(days, 'day') : 'Today') +
          '</span>') +
      (card.editable
        ? '<button type="button" class="bd-edit" data-edit="' +
          card.id +
          '" aria-label="Change ticket ' +
          esc(card.number) +
          '">Change</button>'
        : '') +
      '</div></li>'
    )
  }

  function ticketList(cards, empty, extra) {
    if (!cards.length) return '<p class="hd-empty">' + empty + '</p>'
    return (
      '<ul class="bd-list">' +
      cards
        .map(function (card) {
          return (
            '<li><span class="bd-number">#' +
            esc(card.number) +
            '</span><span class="bd-name">' +
            link(card) +
            ' ' +
            chips(card) +
            (card.blocked
              ? '<small class="bd-blocked"><b>Blocked:</b> ' + esc(card.blocked) + '</small>'
              : '') +
            '</span>' +
            (extra ? extra(card) : '') +
            '</li>'
          )
        })
        .join('') +
      '</ul>'
    )
  }

  // A dialog with a form. `send` gets the values of the form.
  function dialog(head, button, html, send, ready) {
    class FormDialog extends App.ControllerModal {
      content() {
        return '<div class="hd-dialog">' + html + '<p class="hd-error" role="alert"></p></div>'
      }

      render() {
        super.render()
        if (ready) ready(this.el)
      }

      onSubmit(e) {
        var self = this
        var form = this.el.find('form')
        e.preventDefault()
        if (form[0].reportValidity && !form[0].reportValidity()) return
        var values = {}
        form.serializeArray().forEach(function (item) {
          values[item.name] = item.value
        })
        var submit = this.el.find('.js-submit').prop('disabled', true)
        send(
          values,
          function () {
            self.close()
          },
          function (text) {
            submit.prop('disabled', false)
            self.el.find('.hd-error').text(text)
          },
        )
      }
    }
    FormDialog.prototype.head = head
    FormDialog.prototype.buttonSubmit = button
    FormDialog.prototype.buttonClass = 'btn--primary'
    FormDialog.prototype.buttonCancel = 'Cancel'
    return new FormDialog({})
  }

  function field(label, control) {
    return '<label class="hd-field"><span>' + label + '</span>' + control + '</label>'
  }

  function input(name, type, value, more) {
    return (
      '<input class="form-control" name="' +
      name +
      '" type="' +
      type +
      '" value="' +
      esc(value) +
      '" ' +
      (more || '') +
      '>'
    )
  }

  function select(name, list, chosen, empty) {
    return (
      '<select class="form-control" name="' +
      name +
      '">' +
      kit.options(list, chosen, empty) +
      '</select>'
    )
  }

  function area(name) {
    return '<textarea class="form-control" name="' + name + '" rows="2"></textarea>'
  }

  function figure(value, label, alert) {
    return (
      '<div class="hd-figure' +
      (alert ? ' is-alert' : '') +
      '"><strong>' +
      esc(value) +
      '</strong>' +
      label +
      '</div>'
    )
  }

  function previewHtml(card) {
    var column = _.findWhere(COLUMNS, { key: card.column })
    var facts = [
      ['Person', card.owner || 'Nobody yet'],
      ['Asked by', card.customer],
      ['Email', card.email],
      ['Phone', card.phone],
      ['Topic', card.topic],
      ['Created', App.i18n.translateTimestamp(card.created_at)],
    ]
    return (
      '<div class="bd-line"><span>#' +
      esc(card.number) +
      '</span>' +
      chip(
        column.label,
        { open: 'open', closed: 'closed', vendor: 'open' }[card.column] || card.column,
      ) +
      chips(card) +
      '</div><h2 tabindex="-1">' +
      esc(card.title) +
      '</h2>' +
      (card.blocked ? '<p class="bd-blocked"><b>Blocked:</b> ' + esc(card.blocked) + '</p>' : '') +
      '<dl class="bd-facts">' +
      facts
        .map(function (fact) {
          return fact[1] ? '<dt>' + fact[0] + '</dt><dd>' + esc(fact[1]) + '</dd>' : ''
        })
        .join('') +
      (card.messages ? '<dt>AnyDesk</dt><dd>' + kit.anydesk(card.anydesk, card.id) + '</dd>' : '') +
      '</dl>' +
      (card.steps && card.steps.length
        ? '<h3>Checklist</h3><ul class="bd-steps">' +
          card.steps
            .map(function (step) {
              return (
                '<li' +
                (step.done ? ' class="is-done"' : '') +
                '>' +
                (step.done ? 'Done: ' : 'Open: ') +
                esc(step.text) +
                '</li>'
              )
            })
            .join('') +
          '</ul>'
        : '') +
      '<h3>Messages</h3>' +
      (card.messages || [])
        .map(function (message, index) {
          return (
            (index === 1 && card.hidden
              ? '<p class="bd-note">' +
                kit.plural(card.hidden, 'older message') +
                ' in the full ticket</p>'
              : '') +
            '<article class="hd-message' +
            (message.staff ? '' : ' is-mine') +
            '"><div class="hd-message-head"><b>' +
            esc(message.name) +
            '</b>' +
            (message.internal ? chip('Internal', 'normal') : '') +
            '<time>' +
            esc(App.i18n.translateTimestamp(message.created_at)) +
            '</time></div><div class="hd-message-body">' +
            message.html +
            '</div>' +
            (message.files.length
              ? '<ul class="hd-files">' +
                message.files
                  .map(function (file) {
                    return (
                      '<li><a href="' +
                      esc(file.url) +
                      '" target="_blank" rel="noopener">' +
                      esc(file.name) +
                      '</a></li>'
                    )
                  })
                  .join('') +
                '</ul>'
              : '') +
            '</article>'
          )
        })
        .join('') +
      (card.messages ? '' : '<p class="hd-empty">Loading…</p>')
    )
  }

  function burndown(days) {
    var width = 720
    var height = 200
    var top = _.max(
      days.map(function (day) {
        return Math.max(day.pace, day.left || 0)
      }),
    )
    if (!top || days.length < 2) return ''
    var x = function (index) {
      return 34 + (index * (width - 54)) / (days.length - 1)
    }
    var y = function (value) {
      return 12 + (1 - value / top) * (height - 40)
    }
    var path = function (key) {
      return days
        .map(function (day, index) {
          return day[key] === null ? null : x(index).toFixed(1) + ',' + y(day[key]).toFixed(1)
        })
        .filter(Boolean)
        .join(' ')
    }
    var every = Math.ceil(days.length / 7)
    return (
      '<h3>Work left</h3><p class="bd-legend"><span class="is-left">Work left</span><span class="is-pace">Even pace</span></p>' +
      '<svg class="bd-chart" viewBox="0 0 ' +
      width +
      ' ' +
      height +
      '" role="img" aria-label="Work left at the end of each day. The table below has the same numbers.">' +
      [0, top / 2, top]
        .map(function (value) {
          return (
            '<line class="bd-grid" x1="34" x2="' +
            (width - 20) +
            '" y1="' +
            y(value) +
            '" y2="' +
            y(value) +
            '"/><text x="26" y="' +
            (y(value) + 4) +
            '" text-anchor="end">' +
            kit.trim(value) +
            '</text>'
          )
        })
        .join('') +
      '<polyline class="bd-pace" points="' +
      path('pace') +
      '"/><polyline class="bd-left" points="' +
      path('left') +
      '"/>' +
      days
        .map(function (day, index) {
          var label =
            index % every
              ? ''
              : '<text x="' +
                x(index) +
                '" y="' +
                (height - 6) +
                '" text-anchor="middle">' +
                shortDate(day.day) +
                '</text>'
          if (day.left === null) return label
          return (
            label +
            '<circle class="bd-dot" cx="' +
            x(index) +
            '" cy="' +
            y(day.left) +
            '" r="4"/><circle class="bd-hit" cx="' +
            x(index) +
            '" cy="' +
            y(day.left) +
            '" r="14"><title>' +
            shortDate(day.day) +
            ': ' +
            day.left +
            ' left, even pace ' +
            day.pace +
            '</title></circle>'
          )
        })
        .join('') +
      '</svg><details class="bd-table"><summary>Show as a table</summary><table class="hd-table"><thead><tr><th>Day</th><th>Work left</th><th>Even pace</th></tr></thead><tbody>' +
      days
        .map(function (day) {
          return (
            '<tr><td>' +
            shortDate(day.day) +
            '</td><td>' +
            (day.left === null ? '–' : day.left) +
            '</td><td>' +
            day.pace +
            '</td></tr>'
          )
        })
        .join('') +
      '</tbody></table></details>'
    )
  }

  function start(hulas) {
    kit = hulas
    ;({ App, esc, chip } = kit)
    var last = null

    class Board extends App.ControllerAppContent {
      constructor(params) {
        super(params)
        var self = this
        this.tab = params.tab || ''
        this.filters = restore()
        this.navupdate('#ticket/view')
        this.html(
          '<div class="hd bd main flex"><div class="hd-page"><div class="bd-head"><h1>' +
            ({ sprints: 'Sprints', standup: 'Stand-up', reports: 'Reports' }[this.tab] ||
              'Kanban') +
            '</h1></div><div class="bd-body"><p class="hd-empty">Loading…</p></div><p class="hd-sr" role="status"></p></div></div>',
        )
        this.$('.bd-head').append(kit.viewSwitch(this.tab || 'kanban'))
        this.$('.bd').toggleClass('is-kanban', !this.tab)
        this.bindEvents()
        if (last && this.tab !== 'reports') this.show(last)
        this.load()
        this.timer = setInterval(function () {
          if (!document.hidden) self.load()
        }, 60000)
        this.controllerBind(
          'Ticket:create Ticket:update',
          _.debounce(function () {
            self.load()
          }, 1500),
        )
      }

      release() {
        clearInterval(this.timer)
        $(document).off('.hulas-preview')
        this.released = true
      }

      // Drawing again would take the card out of the hand, or close an open list.
      busy() {
        return (
          this.dragged ||
          this.sending ||
          $('.modal').length ||
          this.el.find('.bd-body select:focus').length
        )
      }

      load() {
        var self = this
        if (this.released || this.busy()) return
        kit.api(
          'GET',
          this.tab === 'reports' ? 'board/reports' : 'board',
          null,
          function (data) {
            if (self.tab !== 'reports') last = data
            if (!self.released && !self.busy()) self.show(data)
          },
          function (text) {
            if (!self.released) self.$('.bd-body .hd-empty').first().text(text)
          },
        )
      }

      show(data) {
        var self = this
        var pages = { sprints: this.sprints, standup: this.standup, reports: this.reports }
        var body = this.$('.bd-body')
        var focused = body.find(':focus')
        var key = ['data-edit', 'data-toggle-filter', 'name'].find(function (name) {
          return focused.attr(name)
        })
        var again = key && '[' + key + '="' + focused.attr(key) + '"]'
        var left = this.$('.bd-columns').scrollLeft()
        var tops = {}
        this.$('.bd-column').each(function () {
          tops[$(this).data('column')] = $(this).find('ul').scrollTop()
        })

        this.data = data
        body.html((pages[this.tab] || this.board).call(this))

        this.$('.bd-columns').scrollLeft(left)
        _.each(tops, function (top, column) {
          self.$('[data-column=' + column + '] ul').scrollTop(top)
        })
        if (again) body.find(again).trigger('focus')
        // Keep writing where it was.
        if (again && focused.is('[name=text]')) {
          var at = focused[0].selectionStart
          body.find(again)[0].setSelectionRange(at, at)
        }
      }

      say(text) {
        this.$('[role=status]').last().text(text)
      }

      card(id) {
        return _.findWhere(this.data.cards, { id: Number(id) })
      }

      active() {
        return _.findWhere(this.data.sprints, { status: 'active' })
      }

      sprintOptions() {
        return this.data.sprints.map(function (sprint) {
          return { value: sprint.id, label: sprint.name }
        })
      }

      bindEvents() {
        var self = this
        // Zammad keeps the outer element for the next page, so events belong to the inner one.
        var page = this.$('.bd')
        var column = function (e) {
          return $(e.target).closest('.bd-column')
        }
        page.on('dragstart', '.bd-card', function (e) {
          self.dragged = $(this).data('id')
          e.originalEvent.dataTransfer.effectAllowed = 'move'
          e.originalEvent.dataTransfer.setData('text/plain', String(self.dragged))
          $(this).addClass('is-dragged')
        })
        page.on('dragend', '.bd-card', function () {
          self.dragged = null
          self.$('.is-dragged, .is-over').removeClass('is-dragged is-over')
        })
        page.on('dragover', '.bd-column', function (e) {
          if (!self.dragged) return
          e.preventDefault()
          self.$('.bd-column').not(this).removeClass('is-over')
          $(this).addClass('is-over')
        })
        page.on('drop', '.bd-column', function (e) {
          e.preventDefault()
          var id = self.dragged
          self.dragged = null
          self.$('.is-over').removeClass('is-over')
          if (id) self.drop(self.card(id), column(e).data('column'))
        })
        page.on('click', '[data-edit]', function () {
          self.edit(self.card($(this).data('edit')) || self.previewed)
        })
        // A plain click shows the preview. With Ctrl or Cmd the full ticket opens in a new tab.
        page.on('click', '.bd-body a[href^="#ticket/zoom/"]', function (e) {
          if (e.ctrlKey || e.metaKey || e.shiftKey) return
          e.preventDefault()
          e.stopPropagation()
          self.preview($(this).attr('href').split('/').pop())
        })
        page.on('click', '.bd-card', function (e) {
          if (!$(e.target).closest('button, a').length && !String(window.getSelection())) {
            self.preview($(this).data('id'))
          }
        })
        page.on('click', '.js-close-preview', function () {
          self.closePreview()
        })
        page.on('submit', '.hd-filters', function (e) {
          e.preventDefault()
        })
        var redraw = _.debounce(function () {
          if (!self.released) self.filter('text', self.filters.text)
        }, 150)
        page.on('input', '.hd-filters [name=text]', function () {
          self.filters.text = this.value
          redraw()
        })
        page.on('change', '.hd-filters select', function () {
          self.filter(this.name, this.value)
        })
        page.on('click', '[data-toggle-filter]', function () {
          var name = $(this).data('toggle-filter')
          self.filter(name, !self.filters[name])
          self.$('[data-toggle-filter=' + name + ']').trigger('focus')
        })
        page.on('change', '[data-plan]', function () {
          var { value } = this
          $(this).trigger('blur')
          self.save(self.card($(this).data('plan')), { sprint: value })
        })
        page.on('click', '[data-do]', function () {
          self[$(this).data('do')](_.findWhere(self.data.sprints, { id: $(this).data('sprint') }))
        })
      }

      // The card grows into a larger one on the same spot. What the board knows is there at once.
      preview(id) {
        var self = this
        var again = this.previewed && String(this.previewed.id) === String(id)
        if (!again) {
          if (this.previewed) this.closePreview(true)
          this.openPreview(_.findWhere(this.data.cards || this.data.slow, { id: Number(id) }))
        }
        kit.api('GET', 'board/' + id, null, function (card) {
          if (self.released || !self.previewed || String(self.previewed.id) !== String(id)) return
          self.previewed = card
          var body = self.$('.bd-preview').not('.is-closing').find('.bd-preview-body')
          var reading = body.find('h2').is(':focus')
          body.html(previewHtml(card))
          if (reading) body.find('h2').trigger('focus')
        })
      }

      openPreview(card) {
        var self = this
        var spot = this.spot(card.id)
        // On a phone the sidebar lies over the left edge.
        var edge = Math.max(0, this.$('.bd')[0].getBoundingClientRect().left) + 12
        var width = Math.min(520, window.innerWidth - edge - 12)
        var top = Math.max(
          12,
          Math.min(spot.top, window.innerHeight - 12 - Math.min(600, window.innerHeight - 24)),
        )
        var left = Math.max(edge, Math.min(spot.left, window.innerWidth - width - 12))
        this.previewed = card
        var box = $(
          '<section class="bd-preview" role="dialog" aria-label="Ticket preview"></section>',
        )
          .css({ top: top, left: left, width: width, maxHeight: window.innerHeight - top - 12 })
          .html(
            '<button type="button" class="bd-close js-close-preview" aria-label="Close">' +
              App.Utils.icon('diagonal-cross') +
              '</button><div class="bd-preview-body">' +
              previewHtml(card) +
              '</div><footer><a class="btn btn--primary" href="#ticket/zoom/' +
              card.id +
              '">Open full ticket</a>' +
              (card.editable
                ? '<button type="button" class="btn" data-edit="' + card.id + '">Change</button>'
                : '') +
              '</footer>',
          )
          .appendTo(this.$('.bd'))
        this.grow(box[0], spot)
        box.find('h2').trigger('focus')
        $(document).on('keydown.hulas-preview', function (e) {
          if (e.key === 'Escape' && !$('.modal').length) self.closePreview()
        })
        $(document).on('mousedown.hulas-preview', function (e) {
          if (!$(e.target).closest('.bd-preview, .modal').length) self.closePreview()
        })
      }

      // The card on the board, or the row in a list.
      spot(id) {
        var card = this.$('.bd-card[data-id=' + id + ']')
        if (!card.length) card = this.$('.bd-body a[href="#ticket/zoom/' + id + '"]').first()
        return card.length ? card[0].getBoundingClientRect() : null
      }

      grow(box, spot, back) {
        var full = box.getBoundingClientRect()
        var edge = function (value) {
          return Math.max(0, value) + 'px'
        }
        var small =
          'inset(' +
          [
            edge(spot.top - full.top),
            edge(full.right - spot.right),
            edge(full.bottom - spot.bottom),
            edge(spot.left - full.left),
          ].join(' ') +
          ' round 8px)'
        var steps = [{ clipPath: small }, { clipPath: 'inset(-40px round 8px)' }]
        if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
          steps = [{ opacity: 0 }, { opacity: 1 }]
        }
        return box.animate(back ? steps.reverse() : steps, {
          duration: back ? 160 : 240,
          easing: 'cubic-bezier(0.23, 1, 0.32, 1)',
        })
      }

      closePreview(other) {
        var { id } = this.previewed
        var box = this.$('.bd-preview').not('.is-closing').addClass('is-closing')
        var spot = this.spot(id)
        this.previewed = null
        $(document).off('.hulas-preview')
        if (!box.length) return
        if (spot) {
          this.grow(box[0], spot, true).onfinish = function () {
            box.remove()
          }
        } else box.remove()
        if (!other) {
          this.$('.bd-body a[href="#ticket/zoom/' + id + '"]')
            .first()
            .trigger('focus')
        }
      }

      filter(name, value) {
        this.filters[name] = value
        try {
          sessionStorage.setItem(STORE, JSON.stringify(this.filters))
        } catch {
          // Private windows may refuse storage; the filters still work for this visit.
        }
        this.show(this.data)
      }

      save(card, values, done, failed) {
        var self = this
        this.sending = true
        kit.api(
          'PUT',
          'board/' + card.id,
          values,
          function () {
            self.sending = false
            if (done) done()
            self.load()
            if (self.previewed && self.previewed.id === card.id) self.preview(card.id)
          },
          function (text) {
            self.sending = false
            if (failed) failed(text)
            else kit.notify('error', text)
            self.load()
          },
        )
      }

      drop(card, to) {
        var self = this
        if (!card || card.column === to) return
        if (to === 'vendor') {
          this.sendToVendor(card)
          return
        }
        var move = function () {
          var from = card.column
          card.column = to
          card.since = new Date().toISOString()
          self.show(self.data)
          self.say('Ticket ' + card.number + ' moved to ' + _.findWhere(COLUMNS, { key: to }).label)
          self.save(card, { from: from, column: to })
        }
        if (!EMAILS[to]) {
          move()
          return
        }
        if (to === 'pending') {
          dialog(
            'Ask ' + card.customer,
            'Ask and move',
            QUESTION + '<p class="hd-hint">' + EMAILS.pending + '</p>',
            function (values, close, failed) {
              var data = { from: card.column, column: to, question: values.question }
              var moved = function () {
                close()
                card.column = to
                card.since = new Date().toISOString()
                self.show(self.data)
              }
              self.save(card, data, moved, failed)
            },
            function (el) {
              var button = el.find('.js-submit')
              var label = function () {
                button.text(el.find('textarea').val().trim() ? 'Ask and move' : 'Move only')
              }
              el.find('textarea').on('input', label)
              label()
            },
          )
          return
        }
        dialog('Solved?', 'Move', '<p>' + EMAILS[to] + '</p>', function (values, close) {
          close()
          move()
        })
      }

      sendToVendor(card) {
        var self = this
        kit.api('GET', 'handover/' + card.id, null, function (state) {
          if (!state.companies.length) {
            kit.notify(
              'error',
              'No vendor is ready yet. An administrator can add one under Vendors.',
            )
            return
          }
          kit.handoverDialog(card, 'sent', state, function (data) {
            if (data.mailed === false)
              kit.notify(
                'warning',
                'Saved, but the vendor did not get an email. Please tell them yourself.',
              )
            self.load()
          })
        })
      }

      // Everything a card can do without dragging, for phones and keyboards.
      edit(card) {
        var self = this
        var columns = COLUMNS.filter(function (column) {
          return column.key !== 'vendor' || card.column === 'vendor'
        }).map(function (column) {
          return { value: column.key, label: column.label }
        })
        dialog(
          '#' + card.number + ' ' + card.title,
          'Save',
          (card.column === 'vendor'
            ? '<p class="hd-hint">A vendor works on this. Open the ticket to take it back or to check the fix.</p>'
            : '<label class="hd-field"><span>Move to</span><select class="form-control" name="column">' +
              kit.options(columns, card.column, '').replace(/^<option.*?<\/option>/, '') +
              '</select></label><div class="js-question" hidden>' +
              QUESTION +
              '</div><p class="hd-hint js-email" hidden></p>') +
            field('Person', select('owner_id', this.data.agents, card.owner_id, 'Nobody yet')) +
            field('Size', select('size', SIZES, card.size, 'Not set')) +
            (this.data.sprints.length
              ? field('Sprint', select('sprint', this.sprintOptions(), card.sprint, 'No sprint'))
              : '') +
            field(
              'Blocked because (empty if it is not blocked)',
              input('blocked', 'text', card.blocked, 'maxlength="200"'),
            ),
          function (values, close, failed) {
            var before = {
              owner_id: card.owner_id,
              size: card.size,
              sprint: card.sprint,
              blocked: card.blocked,
            }
            var changed = _.pick(values, function (value, key) {
              return key in before && String(before[key] || '') !== value
            })
            if (values.column && values.column !== card.column) {
              changed.column = values.column
              changed.from = card.column
              if (values.column === 'pending') changed.question = values.question
            }
            if (_.isEmpty(changed)) close()
            else self.save(card, changed, close, failed)
          },
          function (el) {
            el.find('[name=column]').on('change', function () {
              var text = this.value === card.column ? '' : EMAILS[this.value]
              el.find('.js-question').prop('hidden', !text || this.value !== 'pending')
              el.find('.js-email')
                .text(text || '')
                .prop('hidden', !text)
            })
          },
        )
      }

      visible() {
        var { filters } = this
        var active = this.active()
        var text = filters.text.trim().toLowerCase()
        return this.data.cards.filter(function (card) {
          var words = [card.number, card.title, card.customer].join(' ').toLowerCase()
          return (
            words.indexOf(text) !== -1 &&
            (!filters.owner || String(card.owner_id || 'none') === filters.owner) &&
            (!filters.topic || card.topic === filters.topic) &&
            (!filters.severity || card.severity === filters.severity) &&
            (!filters.stuck || card.stuck) &&
            (!filters.blocked || card.blocked) &&
            (!filters.sprint || !active || card.sprint === active.id)
          )
        })
      }

      filterBar(shown) {
        var { data, filters } = this
        var active = this.active()
        var list = function (name, label, choices) {
          return (
            '<label><span class="hd-sr">' +
            label +
            '</span><select name="' +
            name +
            '">' +
            kit.options(choices, filters[name], label) +
            '</select></label>'
          )
        }
        var same = function (names) {
          return names.map(function (name) {
            return { value: name, label: name }
          })
        }
        var toggle = function (name, label) {
          return (
            '<button type="button" class="bd-toggle" data-toggle-filter="' +
            name +
            '" aria-pressed="' +
            Boolean(filters[name]) +
            '">' +
            esc(label) +
            '</button>'
          )
        }
        var count = function (name) {
          return data.cards.filter(function (card) {
            return card[name] && card.column !== 'closed'
          }).length
        }
        return (
          '<form class="hd-filters" aria-label="Filter tickets"><label><span class="hd-sr">Find a ticket</span><input type="search" name="text" placeholder="Number, title or name" autocomplete="off" value="' +
          esc(filters.text) +
          '"></label>' +
          toggle('stuck', "Can't work " + count('stuck')) +
          toggle('blocked', 'Blocked ' + count('blocked')) +
          list(
            'topic',
            'All topics',
            same(_.uniq(_.compact(_.pluck(data.cards, 'topic'))).sort()),
          ) +
          list('severity', 'All severities', same(['High', 'Normal', 'Low'])) +
          list('owner', 'Everyone', [{ value: 'none', label: 'Nobody yet' }].concat(data.agents)) +
          (active ? toggle('sprint', active.name) : '') +
          (_.isEqual(filters, NO_FILTER)
            ? ''
            : '<button type="button" class="hd-clear" data-do="clearFilters">Clear filters</button>') +
          (data.manager
            ? '<button type="button" class="hd-clear" data-do="setLimits">Set limits</button>'
            : '') +
          '<span class="hd-count">Showing ' +
          shown +
          ' of ' +
          kit.plural(data.cards.length, 'ticket') +
          '</span></form>'
        )
      }

      clearFilters() {
        $.extend(this.filters, NO_FILTER)
        this.filter('text', '')
        this.$('[name=text]').trigger('focus')
      }

      board() {
        var { data } = this
        var cards = this.visible()
        return (
          this.filterBar(cards.length) +
          '<div class="bd-columns">' +
          COLUMNS.map(function (column) {
            var own = cards.filter(function (card) {
              return card.column === column.key
            })
            var total = _.where(data.cards, { column: column.key }).length
            var limit = data.limits[column.key]
            var over = limit > 0 && total > limit
            var sorted =
              column.key === 'closed'
                ? _.sortBy(own, 'closed_at').reverse()
                : _.sortBy(own, function (card) {
                    return (
                      (card.stuck ? 0 : 4) +
                      (card.late ? 0 : 2) +
                      (card.severity === 'High' ? 0 : 1)
                    )
                  })
            return (
              '<section class="bd-column' +
              (over ? ' is-full' : '') +
              '" data-column="' +
              column.key +
              '" aria-label="' +
              column.label +
              '"><h2>' +
              column.label +
              ' <span>' +
              own.length +
              (limit > 0 ? ' (limit ' + limit + ')' : '') +
              '</span></h2>' +
              (over
                ? '<p class="bd-full">' +
                  total +
                  ' tickets, limit ' +
                  limit +
                  '. Finish one before you start another.</p>'
                : '') +
              (sorted.length
                ? '<ul>' +
                  sorted
                    .map(function (card) {
                      return cardHtml(card, data.sprints)
                    })
                    .join('') +
                  '</ul>'
                : '<p class="hd-empty">No tickets</p>') +
              (column.key === 'closed' ? '<p class="bd-note">Solved in the last 7 days</p>' : '') +
              '</section>'
            )
          }).join('') +
          '</div>'
        )
      }

      setLimits() {
        var self = this
        var { limits } = this.data
        dialog(
          'Limits',
          'Save',
          '<p>The column turns red when it has more tickets than this. Nobody is stopped. 0 means no limit.</p>' +
            field(
              'In progress',
              input('open', 'number', limits.open || 0, 'min="0" max="99" required'),
            ) +
            field(
              'Waiting for staff',
              input('pending', 'number', limits.pending || 0, 'min="0" max="99" required'),
            ),
          function (values, close, failed) {
            kit.api(
              'PUT',
              'board',
              values,
              function (data) {
                close()
                last = data
                self.show(data)
              },
              failed,
            )
          },
        )
      }

      sprints() {
        var self = this
        var { data } = this
        var action = function (name, label, sprint, primary) {
          return data.manager
            ? '<button type="button" class="btn' +
                (primary ? ' btn--primary' : '') +
                '" data-do="' +
                name +
                '"' +
                (sprint ? ' data-sprint="' + sprint.id + '"' : '') +
                '>' +
                label +
                '</button>'
            : ''
        }
        var plan = function (card) {
          return (
            '<label class="bd-plan"><span class="hd-sr">Sprint of ticket ' +
            esc(card.number) +
            '</span><select data-plan="' +
            card.id +
            '"' +
            (card.editable ? '' : ' disabled') +
            '>' +
            kit.options(self.sprintOptions(), card.sprint, 'No sprint') +
            '</select></label>'
          )
        }
        var sized = function (card) {
          return (
            '<span class="bd-size">' +
            (_.findWhere(SIZES, { value: card.size })?.label.split(':')[0] || 'No size') +
            '</span><span class="bd-owner">' +
            esc(card.owner || 'Nobody yet') +
            '</span>'
          )
        }
        var row = function (card) {
          return sized(card) + plan(card)
        }
        var backlog = data.cards.filter(function (card) {
          return !card.sprint && card.column !== 'closed'
        })
        var panels = data.sprints
          .slice()
          .sort(function (one, two) {
            return (two.status === 'active') - (one.status === 'active') || one.id - two.id
          })
          .map(function (sprint) {
            var cards = _.where(data.cards, { sprint: sprint.id })
            var open = cards.filter(function (card) {
              return card.column !== 'closed'
            })
            var running = sprint.status === 'active'
            var left = Math.ceil((new Date(sprint.to + 'T23:59:59') - Date.now()) / 86400000) - 1
            var { result } = sprint
            return (
              '<section class="hd-panel"><div class="bd-sprint-head"><div><h2>' +
              esc(sprint.name) +
              ' ' +
              chip(running ? 'Running' : 'Planned', running ? 'open' : 'step') +
              '</h2><p>' +
              shortDate(sprint.from) +
              ' to ' +
              shortDate(sprint.to) +
              (sprint.goal ? '. Goal: ' + esc(sprint.goal) : '') +
              '</p></div><div class="bd-buttons">' +
              action('editSprint', 'Edit', sprint) +
              (running
                ? action('completeSprint', 'Complete', sprint, true)
                : action('deleteSprint', 'Delete', sprint) +
                  (self.active() ? '' : action('startSprint', 'Start', sprint, true))) +
              '</div></div>' +
              (running
                ? '<div class="hd-now bd-figures">' +
                  figure(result.done + ' of ' + result.tickets, 'Tickets solved') +
                  figure(result.done_points + ' of ' + result.points, 'Work done') +
                  figure(
                    left < 0 ? 'Over' : left === 0 ? 'Last day' : kit.plural(left, 'day'),
                    'Time left',
                    left < 0,
                  ) +
                  figure(result.added, 'Added after the start') +
                  figure(
                    open.filter(function (card) {
                      return card.blocked
                    }).length,
                    'Blocked',
                  ) +
                  '</div>' +
                  burndown(result.days)
                : '') +
              '<h3>Tickets</h3>' +
              ticketList(
                running ? open : cards,
                running
                  ? 'All tickets are solved.'
                  : 'No tickets yet. Choose this sprint for a ticket in the list below.',
                row,
              ) +
              '</section>'
            )
          })
          .join('')
        return (
          '<div class="bd-sprint-head"><p class="bd-intro">A sprint is a short time, often 2 weeks, for work you can plan, like new laptops or an SAP update. Daily problems stay on the board.</p><div class="bd-buttons">' +
          action('editSprint', 'New sprint', null, !data.sprints.length) +
          '</div></div>' +
          (panels ||
            '<section class="hd-panel"><p class="hd-empty">' +
              (data.manager
                ? 'No sprint yet.'
                : 'No sprint yet. A scrum master or an administrator can add one.') +
              '</p></section>') +
          '<section class="hd-panel"><h2>Not in a sprint (' +
          backlog.length +
          ')</h2>' +
          ticketList(
            backlog,
            'Every open ticket is in a sprint.',
            data.sprints.length ? row : sized,
          ) +
          '</section>'
        )
      }

      editSprint(sprint) {
        var self = this
        var today = new Date()
        var later = new Date()
        later.setDate(today.getDate() + 13)
        var values = sprint || {
          name: '',
          goal: '',
          from: kit.isoDate(today),
          to: kit.isoDate(later),
        }
        dialog(
          sprint ? 'Edit sprint' : 'New sprint',
          'Save',
          field('Name', input('name', 'text', values.name, 'maxlength="80" required')) +
            field(
              'Goal: what should be better at the end?',
              input('goal', 'text', values.goal, 'maxlength="300"'),
            ) +
            field('From', input('from', 'date', values.from, 'required')) +
            field('To', input('to', 'date', values.to, 'required')),
          function (data, close, failed) {
            kit.api(
              sprint ? 'PUT' : 'POST',
              'sprints' + (sprint ? '/' + sprint.id : ''),
              data,
              self.after(close),
              failed,
            )
          },
        )
      }

      after(close) {
        var self = this
        return function () {
          if (close) close()
          // The dialog needs a moment to leave the page.
          setTimeout(function () {
            self.load()
          }, 400)
        }
      }

      startSprint(sprint) {
        kit.api('POST', 'sprints/' + sprint.id + '/start', {}, this.after())
      }

      deleteSprint(sprint) {
        var self = this
        dialog(
          'Delete sprint?',
          'Delete',
          '<p>The tickets stay. They are in no sprint after that.</p>',
          function (data, close, failed) {
            kit.api('DELETE', 'sprints/' + sprint.id, null, self.after(close), failed)
          },
        )
      }

      completeSprint(sprint) {
        var self = this
        var open = sprint.result.tickets - sprint.result.done
        var next = this.data.sprints
          .filter(function (item) {
            return item.status === 'planned'
          })
          .map(function (item) {
            return { value: item.id, label: item.name }
          })
        dialog(
          'Complete ' + sprint.name,
          'Complete',
          (open
            ? field(
                'Move ' + kit.plural(open, 'open ticket') + ' to',
                select('next_id', next, '', 'No sprint'),
              )
            : '<p>All tickets are solved.</p>') +
            field('What went well?', area('good')) +
            field('What should be better?', area('better')) +
            field('What do we change next time?', area('next')),
          function (data, close, failed) {
            kit.api('POST', 'sprints/' + sprint.id + '/complete', data, self.after(close), failed)
          },
        )
      }

      standup() {
        var { data } = this
        var since = data.last_day
        var open = function (card) {
          return card.column !== 'closed'
        }
        var blocked = data.cards.filter(function (card) {
          return card.blocked && open(card)
        })
        var fresh = data.cards.filter(function (card) {
          return !card.owner_id && open(card)
        })
        var who = function (card) {
          return '<span class="bd-owner">' + esc(card.owner || 'Nobody yet') + '</span>'
        }
        var part = function (title, cards) {
          return cards.length
            ? '<h3>' + title + ' (' + cards.length + ')</h3>' + ticketList(cards, '')
            : ''
        }
        return (
          '<p class="bd-intro">For the daily 15 minutes. Start with what is blocked, then go from person to person.</p><section class="hd-panel"><h2>Blocked (' +
          blocked.length +
          ')</h2>' +
          ticketList(blocked, 'Nothing is blocked.', who) +
          '</section><section class="hd-panel"><h2>Nobody works on it yet (' +
          fresh.length +
          ')</h2>' +
          ticketList(fresh, 'Every ticket has a person.') +
          '</section><div class="bd-people">' +
          data.agents
            .map(function (agent) {
              var own = _.where(data.cards, { owner_id: agent.value })
              var solved = own.filter(function (card) {
                return card.closed_at && kit.isoDate(new Date(card.closed_at)) >= since
              })
              var html =
                part('Solved since ' + shortDate(since), solved) +
                part('In progress', _.where(own, { column: 'open' })) +
                part('Not started', _.where(own, { column: 'new' })) +
                part('Waiting for staff', _.where(own, { column: 'pending' })) +
                part('Vendor', _.where(own, { column: 'vendor' }))
              return (
                '<section class="hd-panel"><h2>' +
                esc(agent.label) +
                '</h2>' +
                (html || '<p class="hd-empty">No tickets</p>') +
                '</section>'
              )
            })
            .join('') +
          '</div>'
        )
      }

      reports() {
        var { data } = this
        var note = function (title, text) {
          return text ? '<p><b>' + title + '</b> ' + esc(text) + '</p>' : ''
        }
        return (
          '<div class="hd-now bd-figures bd-figures--four">' +
          figure(data.solved, 'Solved in 90 days') +
          figure(data.per_week, 'Solved per week') +
          figure(kit.duration(data.typical), 'Half are solved within') +
          figure(kit.duration(data.usual), '85 of 100 are solved within') +
          '</div><section class="hd-panel"><h2>Open longer than usual</h2>' +
          ticketList(data.slow, 'No ticket is open longer than usual.', function (card) {
            return (
              '<span class="bd-owner">' +
              esc(card.owner || 'Nobody yet') +
              '</span><span class="bd-size">' +
              kit.age(card.created_at) +
              '</span>'
            )
          }) +
          '</section><section class="hd-panel"><h2>Completed sprints</h2>' +
          (data.sprints.length
            ? '<ul class="bd-past">' +
              data.sprints
                .map(function (sprint) {
                  var { result, notes } = sprint
                  return (
                    '<li><h3>' +
                    esc(sprint.name) +
                    '</h3><p>' +
                    shortDate(sprint.from) +
                    ' to ' +
                    shortDate(sprint.to) +
                    '. ' +
                    result.done +
                    ' of ' +
                    kit.plural(result.tickets, 'ticket') +
                    ' solved, ' +
                    result.done_points +
                    ' of ' +
                    result.points +
                    ' points of work. ' +
                    result.added +
                    ' added after the start.</p>' +
                    note('Goal:', sprint.goal) +
                    note('Went well:', notes && notes.good) +
                    note('Should be better:', notes && notes.better) +
                    note('We change:', notes && notes.next) +
                    '</li>'
                  )
                })
                .join('') +
              '</ul>'
            : '<p class="hd-empty">No sprint is completed yet.</p>') +
          '</section>'
        )
      }
    }
    Board.requiredPermission = 'ticket.agent'

    App.Config.set('board', Board, 'Routes')
    App.Config.set('board/:tab', Board, 'Routes')
  }

  window.HulasBoard = start
})()
