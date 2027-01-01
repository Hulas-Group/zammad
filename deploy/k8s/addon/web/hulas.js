// Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

// Hulas dashboard, ticket filters and ticket buttons, on top of Zammad's own interface.
// This file runs before Zammad defines `__`, and its texts are not in the translation catalog.
/* eslint-disable zammad/zammad-detect-translatable-string */
;(function () {
  'use strict'

  var App

  var PRESETS = [
    { key: 'today', label: 'Today', days: 1 },
    { key: '7', label: '7 days', days: 7 },
    { key: '30', label: '30 days', days: 30 },
    { key: '90', label: '90 days', days: 90 },
  ]
  var STORE = 'hulas-dashboard-filters'
  var REFRESH = 60000

  function esc(value) {
    return App.Utils.htmlEscape(value === null || value === undefined ? '' : String(value))
  }

  function pad(number) {
    return (number < 10 ? '0' : '') + number
  }

  function isoDate(date) {
    return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate())
  }

  function daysAgo(days) {
    var date = new Date()
    date.setDate(date.getDate() - days)
    return isoDate(date)
  }

  function trim(number) {
    return String(Math.round(number * 10) / 10)
  }

  function duration(minutes) {
    if (minutes === null || minutes === undefined) return '–'
    if (minutes < 1) return 'Under 1 min'
    if (minutes < 60) return minutes + ' min'
    if (minutes < 60 * 24) return trim(minutes / 60) + ' h'
    var days = trim(minutes / 60 / 24)
    return days + (days === '1' ? ' day' : ' days')
  }

  function age(iso) {
    return duration(Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000)))
  }

  function plural(count, word) {
    return count + ' ' + word + (count === 1 ? '' : 's')
  }

  // ISO times from the server carry the helpdesk's own offset, so read the parts instead of converting.
  function bucketLabel(iso, unit) {
    var months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ]
    var month = months[parseInt(iso.slice(5, 7), 10) - 1]
    if (unit === 'hour') return iso.slice(11, 16)
    if (unit === 'month') return month + ' ' + iso.slice(0, 4)
    return parseInt(iso.slice(8, 10), 10) + ' ' + month
  }

  function Dashboard(el) {
    this.el = el
    this.filters = this.restore()
    this.el.html(this.frame())
    this.bind()
    this.load()
  }

  Dashboard.prototype.restore = function () {
    var filters
    try {
      filters = JSON.parse(sessionStorage.getItem(STORE))
    } catch {
      filters = null
    }
    return $.extend(
      { preset: '30', from: daysAgo(29), to: isoDate(new Date()), priority_id: '', help_topic: '' },
      filters,
    )
  }

  Dashboard.prototype.store = function () {
    try {
      sessionStorage.setItem(STORE, JSON.stringify(this.filters))
    } catch {
      // Private windows may refuse storage; the filters still work for this visit.
    }
  }

  Dashboard.prototype.frame = function () {
    var presets = PRESETS.concat([{ key: 'custom', label: 'Choose dates' }])
      .map(function (preset) {
        return (
          '<button type="button" class="hd-segment" data-preset="' +
          preset.key +
          '">' +
          preset.label +
          '</button>'
        )
      })
      .join('')

    return (
      '<div class="hd-page">' +
      '<h1>' +
      esc(App.Config.get('product_name')) +
      '</h1>' +
      '<form class="hd-filters" aria-label="Filters">' +
      '<div class="hd-segments" role="group" aria-label="Date range">' +
      presets +
      '</div>' +
      '<div class="hd-dates"><label>From <input type="date" name="from"></label><label>To <input type="date" name="to"></label></div>' +
      '<label class="hd-select"><span class="hd-sr">Severity</span><select name="priority_id"><option value="">All severities</option></select></label>' +
      '<label class="hd-select"><span class="hd-sr">Help topic</span><select name="help_topic"><option value="">All topics</option></select></label>' +
      '<span class="hd-updated" role="status"></span>' +
      '</form>' +
      '<div class="hd-body" aria-live="off"><p class="hd-empty">Loading tickets…</p></div>' +
      '</div>'
    )
  }

  Dashboard.prototype.bind = function () {
    var self = this

    this.el.on('submit', '.hd-filters', function (e) {
      e.preventDefault()
    })
    this.el.on('click', '.hd-segment', function () {
      var key = $(this).data('preset').toString()
      self.filters.preset = key
      self.syncFilters()
      if (key === 'custom') {
        self.store()
        self.el.find('[name=from]').trigger('focus')
        return
      }
      self.load()
    })
    this.el.on('change', '.hd-filters input, .hd-filters select', function () {
      self.filters[this.name] = this.value
      self.load()
    })
    this.el.on('click', '[data-filter]', function () {
      var name = $(this).data('filter')
      var value = String($(this).data('value'))
      self.filters[name] = String(self.filters[name]) === value ? '' : value
      self.load()
    })
    this.el.on('click', '.hd-take', function () {
      self.take($(this))
    })
    this.el.on('mouseenter focus', '.hd-slot', function () {
      self.showTip($(this))
    })
    this.el.on('mouseleave blur', '.hd-slot', function () {
      self.el.find('.hd-tip').removeClass('is-shown')
    })

    this.timer = setInterval(function () {
      if (!document.hidden && self.el.is(':visible')) self.load()
    }, REFRESH)
    this.onTicket = _.debounce(function () {
      if (self.el.is(':visible')) self.load()
    }, 1500)
    App.Event.bind('Ticket:create Ticket:update', this.onTicket, 'hulas-dashboard')
  }

  Dashboard.prototype.release = function () {
    clearInterval(this.timer)
    App.Event.unbindLevel('hulas-dashboard')
    this.el.off()
    this.released = true
  }

  Dashboard.prototype.syncFilters = function () {
    var { filters } = this
    var preset = _.findWhere(PRESETS, { key: filters.preset })
    if (preset) {
      filters.from = daysAgo(preset.days - 1)
      filters.to = isoDate(new Date())
    }

    this.el.find('.hd-segment').each(function () {
      var active = $(this).data('preset').toString() === filters.preset
      $(this).toggleClass('is-active', active).attr('aria-pressed', active)
    })
    this.el.find('.hd-dates').toggleClass('is-shown', filters.preset === 'custom')
    this.el.find('[name=from]').val(filters.from).attr('max', filters.to)
    this.el.find('[name=to]').val(filters.to).attr('min', filters.from)
    this.el.find('[name=priority_id]').val(filters.priority_id)
    this.el.find('[name=help_topic]').val(filters.help_topic)
  }

  Dashboard.prototype.load = function () {
    var self = this
    this.syncFilters()
    this.store()
    if (!this.filters.from || !this.filters.to) return

    this.request = (this.request || 0) + 1
    var { request } = this
    this.el.find('.hd-body').addClass('is-loading')

    App.Ajax.request({
      id: 'hulas-dashboard',
      type: 'GET',
      url: App.Config.get('api_path') + '/hulas/dashboard',
      data: _.pick(this.filters, 'from', 'to', 'priority_id', 'help_topic'),
      processData: true,
      success: function (data) {
        if (self.released || request !== self.request) return
        self.render(data)
      },
      error: function (xhr) {
        if (self.released || request !== self.request || xhr.statusText === 'abort') return
        var detail = xhr.responseJSON && (xhr.responseJSON.error_human || xhr.responseJSON.error)
        self.el.find('.hd-body').removeClass('is-loading')
        self.el
          .find('.hd-updated')
          .addClass('is-error')
          .text(detail || 'Could not load the numbers. Trying again in a minute.')
      },
    })
  }

  Dashboard.prototype.render = function (data) {
    var focused = this.el.find('.hd-body :focus')
    var restore = focused.length
      ? { filter: focused.data('filter'), value: focused.data('value') }
      : null

    this.fillSelect('priority_id', 'All severities', data.options.severity)
    this.fillSelect('help_topic', 'All topics', data.options.topics)
    this.data = data

    this.el
      .find('.hd-body')
      .removeClass('is-loading')
      .html(
        this.now(data.now) +
          '<div class="hd-columns">' +
          '<div class="hd-wide">' +
          this.period(data) +
          this.list(data.list, data.now.open) +
          this.vendors(data.vendors) +
          '</div>' +
          '<div class="hd-side">' +
          this.bars('Severity', data.severity, 'priority_id', 'hd-bars--severity') +
          this.bars('Help topic', data.topics, 'help_topic') +
          this.bars('Part of SAP', data.areas) +
          this.team(data.team) +
          '</div></div>',
      )
    var now = new Date()
    this.el
      .find('.hd-updated')
      .removeClass('is-error')
      .text('Updated ' + pad(now.getHours()) + ':' + pad(now.getMinutes()))

    if (restore && restore.filter) {
      this.el
        .find('[data-filter="' + restore.filter + '"]')
        .filter(function () {
          return $(this).data('value') === restore.value
        })
        .trigger('focus')
    }
  }

  Dashboard.prototype.vendors = function (rows) {
    if (!rows || !rows.length) return ''
    return (
      '<section class="hd-panel"><h2>Vendors</h2><table class="hd-table hd-table--vendors"><thead><tr><th>Name</th><th>With them</th><th>To check</th><th>Fixed</th><th>Time to fix</th><th>Sent back</th></tr></thead><tbody>' +
      rows
        .map(function (row) {
          return (
            '<tr><td>' +
            [
              esc(row.name),
              row.with_vendor,
              row.to_check,
              row.fixed,
              duration(row.fix_minutes),
              row.returned,
            ].join('</td><td>') +
            '</td></tr>'
          )
        })
        .join('') +
      '</tbody></table></section>'
    )
  }

  Dashboard.prototype.fillSelect = function (name, all, options) {
    var html =
      '<option value="">' +
      all +
      '</option>' +
      options
        .map(function (option) {
          return '<option value="' + esc(option.value) + '">' + esc(option.label) + '</option>'
        })
        .join('')
    this.el
      .find('[name=' + name + ']')
      .html(html)
      .val(this.filters[name])
  }

  Dashboard.prototype.now = function (now) {
    var items = [
      { value: now.open, label: 'Open', href: '#ticket/view/all_open' },
      { value: now.unassigned, label: 'Not assigned', href: '#ticket/view/all_unassigned' },
      { value: now.stuck, label: "Can't work", alert: now.stuck > 0 },
      { value: now.mine, label: 'Mine', href: '#ticket/view/my_assigned' },
      { value: now.oldest_at ? age(now.oldest_at) : '–', label: 'Oldest open' },
    ]

    return (
      '<section class="hd-now" aria-label="Open right now">' +
      items
        .map(function (item) {
          var tag = item.href ? 'a' : 'div'
          return (
            '<' +
            tag +
            ' class="hd-figure' +
            (item.alert ? ' is-alert' : '') +
            '"' +
            (item.href ? ' href="' + item.href + '"' : '') +
            '>' +
            '<strong>' +
            esc(item.value) +
            '</strong><span>' +
            esc(item.label) +
            '</span></' +
            tag +
            '>'
          )
        })
        .join('') +
      '</section>'
    )
  }

  Dashboard.prototype.period = function (data) {
    var current = data.period
    var { previous } = data
    var items = [
      { label: 'New', value: current.created, key: 'created', before: previous.created },
      { label: 'Solved', value: current.solved, key: 'solved', before: previous.solved },
      {
        label: 'Typical first reply',
        value: duration(current.reply_minutes),
        before: duration(previous.reply_minutes),
      },
      {
        label: 'Typical time to solve',
        value: duration(current.solve_minutes),
        before: duration(previous.solve_minutes),
      },
    ]

    return (
      '<section class="hd-panel"><h2>New and solved</h2><dl class="hd-period">' +
      items
        .map(function (item) {
          return (
            '<div><dt>' +
            (item.key ? '<i class="hd-key hd-key--' + item.key + '"></i>' : '') +
            esc(item.label) +
            '</dt>' +
            '<dd><strong>' +
            esc(item.value) +
            '</strong><span>' +
            esc(item.before) +
            ' in the period before</span></dd></div>'
          )
        })
        .join('') +
      '</dl>' +
      this.chart(data.series) +
      '</section>'
    )
  }

  Dashboard.prototype.chart = function (series) {
    var { buckets } = series
    var top = _.max(
      buckets.map(function (bucket) {
        return Math.max(bucket.created, bucket.solved)
      }),
    )
    if (!top) return '<p class="hd-empty">No new or solved tickets in these dates.</p>'

    var step = Math.max(1, Math.ceil(top / 4))
    var pow = Math.pow(10, Math.floor(Math.log(step) / Math.LN10))
    step =
      _.find([1, 2, 5, 10], function (factor) {
        return factor * pow >= step
      }) * pow
    var max = Math.ceil(top / step) * step
    var lines = ''
    for (var tick = 0; tick <= max; tick += step) {
      lines +=
        '<span class="hd-line" style="bottom:' +
        (tick / max) * 100 +
        '%"><b>' +
        tick +
        '</b></span>'
    }
    var every = Math.ceil(buckets.length / 8)

    var slots = buckets
      .map(function (bucket, index) {
        var label = (series.unit === 'week' ? 'Week of ' : '') + bucketLabel(bucket.at, series.unit)
        return (
          '<div class="hd-slot" tabindex="0" role="img" data-index="' +
          index +
          '" aria-label="' +
          esc(label + ': ' + bucket.created + ' new, ' + bucket.solved + ' solved') +
          '">' +
          '<i class="hd-column hd-column--created" style="height:' +
          (bucket.created / max) * 100 +
          '%"></i>' +
          '<i class="hd-column hd-column--solved" style="height:' +
          (bucket.solved / max) * 100 +
          '%"></i>' +
          (index % every === 0
            ? '<span class="hd-tick">' + esc(bucketLabel(bucket.at, series.unit)) + '</span>'
            : '') +
          '</div>'
        )
      })
      .join('')

    return (
      '<div class="hd-chart"><div class="hd-plot">' +
      lines +
      '<div class="hd-slots">' +
      slots +
      '</div><div class="hd-tip"></div></div></div>'
    )
  }

  Dashboard.prototype.showTip = function (slot) {
    var { series } = this.data
    var bucket = series.buckets[slot.data('index')]
    var tip = this.el.find('.hd-tip')
    var plot = this.el.find('.hd-plot')
    tip.html(
      '<span>' +
        esc((series.unit === 'week' ? 'Week of ' : '') + bucketLabel(bucket.at, series.unit)) +
        '</span>' +
        '<div><i class="hd-key hd-key--created"></i><strong>' +
        bucket.created +
        '</strong> new</div>' +
        '<div><i class="hd-key hd-key--solved"></i><strong>' +
        bucket.solved +
        '</strong> solved</div>',
    )
    var middle = slot.offset().left - plot.offset().left + slot.outerWidth() / 2
    var half = tip.outerWidth() / 2
    tip.css('left', Math.min(Math.max(middle, half), plot.width() - half)).addClass('is-shown')
  }

  Dashboard.prototype.bars = function (title, rows, filter, modifier) {
    if (!rows.length) return ''
    var { filters } = this
    var max = Math.max(1, _.max(_.pluck(rows, 'count')))

    return (
      '<section class="hd-panel"><h2>' +
      esc(title) +
      '</h2><ul class="hd-bars ' +
      (modifier || '') +
      '">' +
      rows
        .map(function (row, index) {
          var active = filter && String(filters[filter]) === String(row.value)
          var tag = filter ? 'button' : 'div'
          var action = filter
            ? ' type="button" data-filter="' +
              filter +
              '" data-value="' +
              esc(row.value) +
              '" aria-pressed="' +
              active +
              '"'
            : ''
          return (
            '<li><' +
            tag +
            ' class="hd-bar' +
            (active ? ' is-active' : '') +
            '" data-rank="' +
            index +
            '"' +
            action +
            '>' +
            '<span>' +
            esc(row.label) +
            '</span><strong>' +
            row.count +
            '</strong>' +
            '<i><b style="width:' +
            (row.count / max) * 100 +
            '%"></b></i></' +
            tag +
            '></li>'
          )
        })
        .join('') +
      '</ul></section>'
    )
  }

  Dashboard.prototype.team = function (rows) {
    if (!rows.length) return ''
    return (
      '<section class="hd-panel"><h2>Team</h2><table class="hd-table hd-table--team"><thead><tr><th>Name</th><th>Open now</th><th>Solved</th></tr></thead><tbody>' +
      rows
        .map(function (row) {
          return (
            '<tr><td>' +
            esc(row.name) +
            '</td><td>' +
            row.open +
            '</td><td>' +
            row.solved +
            '</td></tr>'
          )
        })
        .join('') +
      '</tbody></table></section>'
    )
  }

  Dashboard.prototype.list = function (rows, open) {
    var head = '<section class="hd-panel"><h2>Work on these first</h2>'
    if (!rows.length) return head + '<p class="hd-empty">Nothing is open. Good work.</p></section>'

    return (
      head +
      '<table class="hd-table hd-table--list"><thead><tr><th>Ticket</th><th>Severity</th><th>Open for</th><th>Owner</th></tr></thead><tbody>' +
      rows
        .map(function (row) {
          var owner = esc(row.owner)
          if (!row.owner) {
            owner = row.editable
              ? '<button type="button" class="hd-take" data-id="' +
                row.id +
                '" aria-label="Take ticket ' +
                esc(row.number) +
                '">Take it</button>'
              : 'Nobody'
          }
          var details = [row.customer, row.topic].filter(Boolean).join(', ')
          return (
            '<tr><td><a href="#ticket/zoom/' +
            row.id +
            '">' +
            esc(row.title) +
            '</a><small>' +
            esc(details) +
            '</small></td>' +
            '<td><span class="hd-severity' +
            (row.stuck || row.priority === 'High' ? ' is-high' : '') +
            '">' +
            esc(row.priority) +
            (row.stuck ? ", can't work" : '') +
            '</span></td>' +
            '<td>' +
            esc(age(row.created_at)) +
            '</td><td>' +
            owner +
            '</td></tr>'
          )
        })
        .join('') +
      '</tbody></table>' +
      (open > rows.length
        ? '<a class="hd-more" href="#ticket/view/all_open">See all ' +
          plural(open, 'open ticket') +
          '</a>'
        : '') +
      '</section>'
    )
  }

  Dashboard.prototype.take = function (button) {
    var self = this
    button.prop('disabled', true).text('Taking…')
    App.Ajax.request({
      id: 'hulas-take-' + button.data('id'),
      type: 'PUT',
      url: App.Config.get('api_path') + '/tickets/' + button.data('id'),
      data: JSON.stringify({ owner_id: App.Session.get('id'), state: 'open' }),
      processData: true,
      success: function () {
        self.load()
      },
      error: function () {
        button.prop('disabled', false).text('Take it')
        self.el
          .find('.hd-updated')
          .addClass('is-error')
          .text('Could not take the ticket. Please try again.')
      },
    })
  }

  function chip(label, kind) {
    return '<span class="hd-chip hd-chip--' + esc(kind) + '">' + esc(label) + '</span>'
  }

  function optionLabel(name, value) {
    var attribute = _.findWhere(App.Ticket.configure_attributes, { name: name })
    var options = (attribute && (attribute.historical_options || attribute.options)) || {}
    if (!value) return ''
    if (!_.isArray(options)) return options[value] || value
    var option = _.findWhere(options, { value: value })
    return option ? option.name : value
  }

  var STEPS = [
    { key: 'new', label: 'New' },
    { key: 'open', label: 'In progress' },
    { key: 'pending', label: 'Waiting' },
    { key: 'closed', label: 'Solved' },
  ]

  function stepOf(ticket) {
    var state = App.TicketState.findNative(ticket.state_id)
    var type = state && App.TicketStateType.findNative(state.state_type_id)
    var name = type ? type.name : 'open'
    if (name === 'new') return 'new'
    if (name.indexOf('pending') === 0) return 'pending'
    return name === 'closed' || name === 'merged' ? 'closed' : 'open'
  }

  function facts(ticket) {
    var priority = App.TicketPriority.findNative(ticket.priority_id)
    var severity = priority ? priority.name.replace(/^\d+\s+/, '') : ''
    var step = stepOf(ticket)
    var created = new Date(ticket.created_at)

    return {
      number: ticket.number,
      title: ticket.title,
      step: step,
      state: _.findWhere(STEPS, { key: step }).label,
      severity: severity.charAt(0).toUpperCase() + severity.slice(1),
      stuck: ticket.can_work === 'no' && step !== 'closed',
      topic: [
        optionLabel('help_topic', ticket.help_topic),
        optionLabel('sap_area', ticket.sap_area),
      ]
        .filter(Boolean)
        .join(', '),
      date: bucketLabel(isoDate(created), 'day'),
      agent: App.User.current().permission('ticket.agent'),
    }
  }

  function notify(type, text) {
    App.Event.trigger('notify', { type: type, msg: App.Utils.htmlEscape(text) })
  }

  function api(type, path, data, done, failed) {
    App.Ajax.request({
      id: 'hulas-' + type + path,
      type: type,
      url: App.Config.get('api_path') + '/hulas/' + path,
      data: data && JSON.stringify(data),
      processData: true,
      success: done,
      error: function (xhr) {
        if (xhr.statusText === 'abort') return
        var answer = xhr.responseJSON || {}
        var text = answer.error_human || answer.error || 'This did not work. Please try again.'
        if (failed) failed(text, xhr.status)
        else notify('error', text)
      },
    })
  }

  var ANYDESK = /^(\d{9,10}|[\w.-]{1,60}@[\w.-]{1,60})$/
  var ANYDESK_HELP =
    'Open AnyDesk on your computer and copy the number under "Your address". You enter it only once. IT still cannot connect before you press Accept.'

  function anydeskId(text) {
    return String(text || '').replace(/\s/g, '')
  }

  // IT connects with a click, because AnyDesk opens links of its own. Without a ticket, it is the person's own ID.
  function anydesk(id, ticketId) {
    var known = ANYDESK.test(id || '')
    var shown = /^\d+$/.test(id) ? id.replace(/\B(?=(\d{3})+$)/g, ' ') : id
    return (
      '<span class="hd-anydesk">' +
      (known && ticketId
        ? '<a class="btn btn--primary" href="anydesk:' + esc(id) + '">Connect</a>'
        : '') +
      (known ? '<span>' + esc(shown) + '</span>' : '') +
      '<button type="button" data-anydesk="' +
      esc(known ? id : '') +
      '" data-ticket="' +
      esc(ticketId || '') +
      '">' +
      (known ? 'Edit' : 'Add ID') +
      '</button></span>'
    )
  }

  function saveAnydesk(id, ticketId, done, failed) {
    api('PUT', 'anydesk', { anydesk_id: id, ticket_id: ticketId || undefined }, done, failed)
  }

  function installAnydesk() {
    $(document).on('click', '[data-anydesk]', function () {
      var place = $(this).closest('.hd-anydesk')
      var ticketId = $(this).data('ticket')
      var old = String($(this).attr('data-anydesk'))
      class AnydeskDialog extends App.ControllerModal {
        content() {
          return (
            '<div class="hd-dialog"><label class="hd-field"><span>AnyDesk ID</span><input class="form-control" name="anydesk" maxlength="121" autocomplete="off" value="' +
            esc(old) +
            '"></label><p class="hd-hint">' +
            (ticketId
              ? 'It is saved for this person and shown on all their tickets. Leave it empty to remove it.'
              : ANYDESK_HELP) +
            '</p><p class="hd-error" role="alert"></p></div>'
          )
        }

        onSubmit(e) {
          var self = this
          e.preventDefault()
          saveAnydesk(
            this.el.find('[name=anydesk]').val(),
            ticketId,
            function (answer) {
              place.replaceWith(anydesk(answer.anydesk_id, ticketId))
              self.close()
            },
            function (text) {
              self.el.find('.hd-error').text(text)
            },
          )
        }
      }
      AnydeskDialog.prototype.head = 'AnyDesk ID'
      AnydeskDialog.prototype.buttonSubmit = 'Save'
      AnydeskDialog.prototype.buttonClass = 'btn--primary'
      AnydeskDialog.prototype.buttonCancel = 'Cancel'
      return new AnydeskDialog({})
    })

    // Staff enter it with a new ticket. After that, the form already knows it.
    var Form = App.Config.get('customer_ticket_new', 'Routes')
    if (!Form) return
    var { render, submit } = Form.prototype
    Form.prototype.render = function () {
      var result = render.apply(this, arguments)
      var user = App.User.current()
      if (user) {
        this.$('.formset-inset').append(
          '<div class="form-group hd-anydesk-field"><label for="hd-anydesk-id">AnyDesk ID (if you have one)</label><input id="hd-anydesk-id" class="form-control" maxlength="121" autocomplete="off" aria-describedby="hd-anydesk-help" value="' +
            esc(user.anydesk_id) +
            '"><p class="hd-hint" id="hd-anydesk-help">' +
            ANYDESK_HELP +
            '</p><p class="hd-error" role="alert"></p></div>',
        )
      }
      return result
    }
    Form.prototype.submit = function (e) {
      var field = this.$('#hd-anydesk-id')
      var user = App.User.current()
      var id = anydeskId(field.val())
      if (id && !ANYDESK.test(id)) {
        e.preventDefault()
        this.$('.hd-anydesk-field .hd-error').text(
          'An AnyDesk ID has 9 or 10 digits. Please check it, or leave it empty.',
        )
        field.trigger('focus')
        return undefined
      }
      if (field.length && id !== String(user.anydesk_id || '')) {
        saveAnydesk(id, null, function (answer) {
          user.anydesk_id = answer.anydesk_id
        })
      }
      return submit.apply(this, arguments)
    }
  }

  function summary(ticket) {
    var data = facts(ticket)
    var agent = ticket.currentView() !== 'customer'
    var owner = ticket.owner_id > 1 && App.User.findNative(ticket.owner_id)
    var mine = ticket.owner_id === App.Session.get('id')
    var customer = App.User.findNative(ticket.customer_id)
    var source = App.TicketArticleType.findNative(ticket.create_article_type_id)
    var sources = { email: 'Email', web: 'Web form', phone: 'Phone', note: 'Note' }
    var rows = [
      ['Requested by', customer && customer.displayName()],
      ['Email', customer && customer.email],
      ['Phone', customer && (customer.phone || customer.mobile)],
      ['AnyDesk', customer && anydesk(customer.anydesk_id, agent && ticket.id), true],
      ['Help topic', optionLabel('help_topic', ticket.help_topic)],
      ['Part of SAP', optionLabel('sap_area', ticket.sap_area)],
      ['Can still work', optionLabel('can_work', ticket.can_work)],
      ['Created', App.i18n.translateTimestamp(ticket.created_at)],
      ['Last change', App.i18n.translateTimestamp(ticket.updated_at)],
      ['Came in by', source && (sources[source.name] || source.name)],
    ]
    if (!agent) rows = rows.slice(3, 9)

    return (
      '<section class="hd-summary" aria-label="Ticket details"><div class="hd-summary-top"><span class="hd-summary-number">#' +
      esc(data.number) +
      '</span>' +
      (agent ? chip(data.severity, data.severity.toLowerCase()) : '') +
      (data.stuck ? chip("Can't work", 'stuck') : '') +
      (agent && ticket.blocked_reason ? chip('Blocked: ' + ticket.blocked_reason, 'stuck') : '') +
      '<span class="hd-owner"><span>Assigned to <b>' +
      esc(owner ? owner.displayName() : 'nobody yet') +
      '</b></span>' +
      (agent && !mine && ticket.editable()
        ? '<button type="button" class="hd-take">Take it</button>'
        : '') +
      '</span></div><ol class="hd-steps">' +
      STEPS.map(function (step) {
        var current = step.key === data.step
        return (
          '<li' +
          (current ? ' class="is-current hd-chip--' + step.key + '" aria-current="step"' : '') +
          '>' +
          step.label +
          '</li>'
        )
      }).join('') +
      '</ol><dl class="hd-details">' +
      rows
        .map(function (row) {
          var value = row[2] ? row[1] : esc(row[1] || '–')
          return '<div><dt>' + row[0] + '</dt><dd>' + value + '</dd></div>'
        })
        .join('') +
      '</dl></section>'
    )
  }

  function confirmDelete(sidebar) {
    var { ticket } = sidebar
    return new App.ControllerConfirm({
      head: 'Delete ticket #' + ticket.number + '?',
      message:
        'The ticket, its messages and its files are deleted for good. This cannot be undone.',
      buttonSubmit: 'Delete',
      buttonClass: 'btn--danger',
      container: sidebar.el.closest('.content'),
      callback: function () {
        App.Ajax.request({
          id: 'hulas-delete-' + ticket.id,
          type: 'DELETE',
          url: App.Config.get('api_path') + '/tickets/' + ticket.id,
          success: function () {
            App.Event.trigger('taskClose', ['Ticket-' + ticket.id])
            // Zammad reloads the lists after a change to a ticket, but not after a deletion.
            _.each(App.OverviewIndexCollection.get(), function (list) {
              if (App.OverviewListCollection.get(list.link)) {
                App.OverviewListCollection.fetch(list.link)
              }
            })
          },
          error: function () {
            App.Event.trigger('notify', {
              type: 'error',
              msg: 'Could not delete the ticket. Please try again.',
            })
          },
        })
      },
    })
  }

  var SELECTS = [
    { name: 'topic', label: 'All topics' },
    { name: 'severity', label: 'All severities' },
    { name: 'step', label: 'All states' },
    { name: 'owner', label: 'Everyone' },
    { name: 'days', label: 'Any date' },
  ]
  var EMPTY = { stuck: '', text: '', topic: '', severity: '', step: '', owner: '', days: '' }
  var DATES = { 1: 'Today', 7: 'Last 7 days', 30: 'Last 30 days', 90: 'Last 90 days' }

  function severityOf(ticket) {
    var priority = App.TicketPriority.findNative(ticket.priority_id)
    return priority ? priority.name.replace(/^\d+\s+/, '') : ''
  }

  function isStuck(ticket) {
    return ticket.can_work === 'no'
  }

  function matches(ticket, filter) {
    if (filter.stuck && !isStuck(ticket)) return false
    if (filter.topic && ticket.help_topic !== filter.topic) return false
    if (filter.severity && severityOf(ticket) !== filter.severity) return false
    if (filter.step && stepOf(ticket) !== filter.step) return false
    if (filter.owner && String(ticket.owner_id || 1) !== filter.owner) return false
    if (filter.days && isoDate(new Date(ticket.created_at)) < daysAgo(filter.days - 1)) return false
    if (!filter.text) return true

    var customer = App.User.findNative(ticket.customer_id)
    var text = [ticket.number, ticket.title, customer && customer.displayName()].join(' ')
    return text.toLowerCase().indexOf(filter.text.trim().toLowerCase()) !== -1
  }

  function choiceOf(name, ticket) {
    if (name === 'topic') {
      return [ticket.help_topic, optionLabel('help_topic', ticket.help_topic)]
    }
    if (name === 'severity') {
      var severity = severityOf(ticket)
      return [severity, severity.charAt(0).toUpperCase() + severity.slice(1)]
    }
    if (name === 'step') {
      var step = stepOf(ticket)
      return [step, _.findWhere(STEPS, { key: step }).label]
    }
    var owner = ticket.owner_id > 1 && App.User.findNative(ticket.owner_id)
    return [ticket.owner_id || 1, owner ? owner.displayName() : 'Not assigned']
  }

  // Value and label of each choice, with the number of tickets.
  function filterChoices(name, tickets) {
    if (name === 'days') return $.extend({}, DATES)
    var choices = {}
    var counts = {}
    tickets.forEach(function (ticket) {
      var choice = choiceOf(name, ticket)
      if (!choice[0]) return
      counts[choice[0]] = (counts[choice[0]] || 0) + 1
      choices[choice[0]] = choice[1] + ' (' + counts[choice[0]] + ')'
    })
    return choices
  }

  var VIEWS = [
    { key: 'kanban', label: 'Kanban', target: '#board' },
    { key: 'list', label: 'List', target: '#ticket/view' },
    { key: 'sprints', label: 'Sprints', target: '#board/sprints' },
    { key: 'standup', label: 'Stand-up', target: '#board/standup' },
    { key: 'reports', label: 'Reports', target: '#board/reports' },
  ]
  var STYLE = 'hulas-ticket-view'

  // The same switch stands above the list and the board. The last choice opens next time.
  function viewSwitch(current) {
    return $('<nav class="hd-segments hd-views" aria-label="Ticket views"></nav>')
      .html(
        VIEWS.map(function (view) {
          var active = view.key === current
          return (
            '<a class="hd-segment' +
            (active ? ' is-active" aria-current="page' : '') +
            '" data-view="' +
            view.key +
            '" href="' +
            view.target +
            '">' +
            view.label +
            '</a>'
          )
        }).join(''),
      )
      .on('click', '[data-view]', function () {
        var view = $(this).data('view')
        if (view === 'list' || view === 'kanban')
          App.LocalStorage.set(STYLE, view, App.Session.get('id'))
      })
  }

  function listTabs(view) {
    return (App.OverviewIndexCollection.get() || [])
      .map(function (item) {
        var active = item.link === view
        return (
          '<a class="hd-segment' +
          (active ? ' is-active" aria-current="page' : '') +
          '" href="#ticket/view/' +
          esc(item.link) +
          '">' +
          esc(App.i18n.translatePlain(item.name)) +
          ' <b>' +
          esc(item.count) +
          '</b></a>'
        )
      })
      .join('')
  }

  // One bar above the ticket lists: the lists as tabs, and filters for the tickets the list has loaded.
  function installListFilters() {
    var Overview = App.TicketOverview.prototype
    var { show } = Overview
    Overview.show = function (params) {
      var kanban = App.LocalStorage.get(STYLE, App.Session.get('id')) !== 'list'
      if (!params.view && kanban && this.permissionCheck('ticket.agent')) {
        this.navigate('#board', { hideCurrentLocationFromHistory: true })
        return
      }
      return show.apply(this, arguments)
    }

    var Table = App.TicketOverviewTable.prototype
    var { render, updateTable } = Table
    var Navbar = App.TicketOverviewNavbar.prototype
    var renderNavbar = Navbar.render
    var known = {}
    // Kept while switching lists.
    var filter = $.extend({}, EMPTY)

    Navbar.render = function () {
      var result = renderNavbar.apply(this, arguments)
      if (!this.vertical) this.el.closest('.content').find('.hd-lists').html(listTabs(this.view))
      return result
    }

    function loaded(data) {
      return data.tickets
        .map(function (row) {
          return App.Ticket.findNative(row.id)
        })
        .filter(Boolean)
    }

    function narrowed(data) {
      var ids = {}
      loaded(data).forEach(function (ticket) {
        if (matches(ticket, filter)) ids[ticket.id] = true
      })
      return $.extend({}, data, {
        tickets: data.tickets.filter(function (row) {
          return ids[row.id]
        }),
      })
    }

    function refresh(self) {
      var bar = self.el.find('.hd-list-filters')
      if (!bar.length) return
      var tickets = loaded(self.hulasData)
      var shown = narrowed(self.hulasData).tickets.length

      bar
        .find('.hd-stuck')
        .toggleClass('is-set', Boolean(filter.stuck))
        .attr('aria-pressed', String(Boolean(filter.stuck)))
        .find('b')
        .text(tickets.filter(isStuck).length)
      SELECTS.forEach(function (item) {
        var choices = filterChoices(item.name, tickets)
        var value = filter[item.name]
        if (value && !choices[value]) {
          choices[value] = known[item.name][value].replace(/\(\d+\)$/, '(0)')
        }
        known[item.name] = $.extend(known[item.name], choices)
        var options = _.map(choices, function (label, key) {
          return '<option value="' + esc(key) + '">' + esc(label) + '</option>'
        })
        bar
          .find('[name=' + item.name + ']')
          .html('<option value="">' + item.label + '</option>' + options.join(''))
          .val(value)
          .toggleClass('is-set', Boolean(value))
      })
      bar.find('.hd-count').text('Showing ' + shown + ' of ' + plural(tickets.length, 'ticket'))
      bar.find('.hd-clear').toggle(_.some(filter))
      self.el.find('.hd-none').toggle(shown === 0)
    }

    function apply(self) {
      // Hidden tickets must not stay selected for a change to several tickets at once.
      self.el
        .find('input[name="bulk"]:checked, input[name="bulk_all"]:checked')
        .prop('checked', false)
      if (self.bulkForm) self.bulkForm.hide()
      if (self.table) updateTable.call(self, narrowed(self.hulasData))
      refresh(self)
    }

    function addBar(self) {
      var bar = $(
        '<nav class="hd-segments hd-lists" aria-label="Ticket lists"></nav>' +
          '<form class="hd-filters hd-list-filters" aria-label="Filter tickets">' +
          '<label class="hd-select"><span class="hd-sr">Find in this list</span><input type="search" name="text" placeholder="Number, title or name" autocomplete="off"></label>' +
          '<button type="button" class="hd-stuck">Can\'t work <b></b></button>' +
          SELECTS.map(function (item) {
            return (
              '<label class="hd-select"><span class="hd-sr">' +
              item.label +
              '</span><select name="' +
              item.name +
              '"></select></label>'
            )
          }).join('') +
          '<button type="button" class="hd-clear">Clear filters</button><span class="hd-count" role="status"></span></form>',
      )
      bar.filter('.hd-lists').html(listTabs(self.view))
      bar.find('[name=text]').val(filter.text)
      bar.on('submit', function (e) {
        e.preventDefault()
      })
      bar.on('click', '.hd-stuck', function () {
        filter.stuck = filter.stuck ? '' : 'yes'
        apply(self)
      })
      bar.on('change', 'select', function () {
        filter[this.name] = $(this).val()
        apply(self)
      })
      bar.on(
        'input',
        '[name=text]',
        _.debounce(function () {
          filter.text = $(this).val()
          apply(self)
        }, 150),
      )
      bar.on('click', '.hd-clear', function () {
        $.extend(filter, EMPTY)
        bar.find('[name=text]').val('').trigger('focus')
        apply(self)
      })
      self.el.find('.page-header').first().append(viewSwitch('list')).after(bar)
      self.el
        .find('.table-overview')
        .after('<p class="hd-none">No tickets match these filters.</p>')
    }

    Table.render = function (data) {
      data = data || (this.view && App.OverviewListCollection.get(this.view))
      if (!data || !data.tickets || !this.permissionCheck('ticket.agent')) {
        return render.call(this, data)
      }
      this.hulasData = data
      var result = render.call(this, narrowed(data))
      addBar(this)
      refresh(this)
      return result
    }
    Table.updateTable = function (data) {
      if (!this.table || !this.hulasData || !data || !data.tickets) {
        return updateTable.apply(this, arguments)
      }
      this.hulasData = data
      var result = updateTable.call(this, narrowed(data))
      refresh(this)
      return result
    }
  }

  // The settings by task. A screen that is missing here goes to Advanced, so an update cannot hide one.
  // Second value: what the screen is for, when Zammad's name does not say it.
  var SETTINGS = [
    [
      'People',
      [
        ['User'],
        ['Role', 'Permissions'],
        ['Group'],
        ['Organization'],
        ['HulasVendors', 'Outside help'],
      ],
    ],
    [
      'Tickets',
      [
        ['SystemObject', 'Form fields'],
        ['CoreWorkflowObject', 'Form rules'],
        ['Overview', 'Ticket lists'],
        ['Macros', 'Ticket buttons'],
        ['TextModule', 'Ready replies'],
        ['Templates', 'Filled-in tickets'],
        ['Tags'],
        ['SettingTicket', 'Number and options'],
      ],
    ],
    [
      'Automation',
      [
        ['TicketRules', 'Topic and person'],
        ['Trigger', 'Emails and more'],
        ['Job', 'Repeating jobs'],
        ['Sla', 'Time limits'],
        ['Calendars', 'Working hours'],
        ['Webhook', 'Teams messages'],
      ],
    ],
    ['Email', [['microsoftGraph'], ['Email', 'Other mailboxes, signatures']]],
    ['Help pages', [['KnowledgeBase']]],
    [
      'System',
      [['SettingBranding', 'Name and logo'], ['SettingSystem'], ['SettingSecurity', 'Sign-in']],
    ],
  ]

  function options(list, chosen, empty) {
    return [{ value: '', label: empty }]
      .concat(list)
      .map(function (item) {
        var selected = String(item.value) === String(chosen || '') ? ' selected' : ''
        return (
          '<option value="' + esc(item.value) + '"' + selected + '>' + esc(item.label) + '</option>'
        )
      })
      .join('')
  }

  // Tickets that an outside company works on. IT uses a bar inside the ticket, the vendor an own screen.
  var VENDOR_STEPS = {
    sent: { label: 'With vendor', kind: 'open' },
    fixed: { label: 'Check the fix', kind: 'new' },
    done: { label: 'Done', kind: 'closed' },
  }
  var VENDOR_EVENTS = {
    original: 'First message',
    sent: 'Sent to vendor',
    message: 'Message',
    fixed: 'Fixed',
    returned: 'Not fixed yet',
    accepted: 'Fix works',
    recalled: 'Taken back',
  }

  function readFiles(input) {
    return Promise.all(
      _.map(input.files, function (file) {
        return new Promise(function (resolve, reject) {
          var reader = new FileReader()
          reader.onload = function () {
            resolve({ name: file.name, type: file.type, data: reader.result.split(',')[1] || '' })
          }
          reader.onerror = reject
          reader.readAsDataURL(file)
        })
      }),
    )
  }

  function isVendor() {
    var user = App.User.current()
    return Boolean(user && user.permission('hulas_vendor') && !user.permission('ticket.agent'))
  }

  // What happened, as HTML. Zammad's own texts only say "updated".
  function noticeText(kind, name, title, own) {
    var ticket = '<b>' + esc(title) + '</b>'
    var who = esc(name || '')
    var texts = {
      created: [who + ' created ' + ticket, ticket + ' was created'],
      solved: [who + ' solved ' + ticket, ticket + ' is solved'],
      waiting: [who + ' is waiting for an answer: ' + ticket, 'We wait for an answer: ' + ticket],
      reopened: [who + ' opened ' + ticket + ' again', ticket + ' is open again'],
      assigned: own
        ? [who + ' assigned ' + ticket + ' to you', ticket + ' is assigned to you']
        : [
            (own === undefined ? 'An IT person now has ' : who + ' assigned ') + ticket,
            'An IT person now has ' + ticket,
          ],
      reply: [who + ' answered: ' + ticket, 'New answer: ' + ticket],
      note: [who + ' wrote a note: ' + ticket, 'New note: ' + ticket],
      started: [who + ' started work on ' + ticket, 'Work has started on ' + ticket],
      vendor: [who + ' wrote to you: ' + ticket, 'IT wrote to you: ' + ticket],
      fixed: [who + ' says this is fixed: ' + ticket, 'The vendor says this is fixed: ' + ticket],
    }[kind]
    return texts && texts[who ? 0 : 1]
  }

  // Inside Zammad while it is in front, otherwise as a notification of the browser.
  function showNotice(data) {
    if (!document.hasFocus()) {
      if (window.Notification && Notification.permission === 'granted') {
        App.Event.trigger('notifyDesktop', { title: data.title, url: data.url })
      }
      return
    }
    if (data.url && window.location.hash === data.url) return
    var box = $('.hd-toasts')
    if (!box.length) box = $('<div class="hd-toasts" role="status"></div>').appendTo('body')
    var toast = $('<div class="hd-toast"></div>').append(
      $('<a></a>')
        .attr('href', data.url || '#')
        .html(data.html || esc(data.title)),
      $('<button type="button" aria-label="Close"></button>').html(
        App.Utils.icon('diagonal-cross'),
      ),
    )
    var timer
    var close = function () {
      clearTimeout(timer)
      toast.addClass('is-leaving')
      setTimeout(function () {
        toast.remove()
      }, 160)
    }
    var wait = function () {
      clearTimeout(timer)
      timer = setTimeout(close, 7000)
    }
    toast.on('click', close).on('mouseenter focusin', function () {
      clearTimeout(timer)
    })
    toast.on('mouseleave focusout', wait)
    box.children().slice(0, -2).remove()
    box.append(toast)
    wait()
  }

  // Browsers only ask for permission after a click.
  function addAllow(list) {
    list.find('.hd-allow').remove()
    if (!window.Notification || Notification.permission === 'granted') return
    var blocked = Notification.permission === 'denied'
    var row = $('<div class="hd-allow"></div>').insertAfter(
      list.find('.popover-notificationsHeader'),
    )
    if (blocked) {
      row.text('Your browser blocks notifications. Allow them in the site settings of the browser.')
      return
    }
    $(
      '<button type="button" class="btn">Turn on notifications</button><span>See news while you work in another window.</span>',
    ).appendTo(row)
    row.on('click', 'button', function () {
      Notification.requestPermission().then(function () {
        addAllow(list)
      })
    })
  }

  // The list of staff and vendors. IT has Zammad's own list.
  function ownNotices(navigation) {
    var known = null
    var items = []
    var el = $(
      '<div class="popover popover--notifications right js-notificationsContainer" role="dialog" aria-label="Notifications"><div class="arrow"></div><div class="popover-notificationsHeader"><div class="popover-title">Notifications</div><div class="popover-notificationsActions"><button type="button" class="btn btn--text btn--subtle btn--no-margin js-read">Mark all as read</button><button type="button" class="btn btn--text btn--subtle btn--no-margin js-sound"></button></div></div><div class="popover-content hd-notices"></div></div>',
    ).appendTo(navigation.appEl)
    var url = function (item) {
      return (isVendor() ? '#vendor/' : '#ticket/zoom/') + item.ticket_id
    }
    var text = function (item) {
      return noticeText(item.kind, item.name, '#' + item.number + ' ' + item.title)
    }
    var draw = function () {
      var unseen = _.where(items, { seen: false }).length
      $('.js-notificationsCounter').text(unseen || '')
      el.find('.js-read').toggleClass('hide', !unseen)
      el.find('.js-sound').text(
        App.OnlineNotification.soundEnabled() ? 'Turn sound off' : 'Turn sound on',
      )
      el.find('.hd-notices').html(
        items
          .map(function (item) {
            return (
              '<a href="' +
              url(item) +
              '"' +
              (item.seen ? ' class="is-seen"' : '') +
              '><span>' +
              text(item) +
              '</span>' +
              App.ViewHelpers.humanTime(item.created_at) +
              '</a>'
            )
          })
          .join('') || '<p>No notifications</p>',
      )
    }
    var mark = function (data, which) {
      if (!which.length) return
      which.forEach(function (item) {
        item.seen = true
      })
      draw()
      api('PUT', 'notices', data, null, function () {})
    }
    // An opened ticket counts as read.
    var read = function () {
      var found = window.location.hash.match(/^#(?:vendor|ticket\/zoom)\/(\d+)/)
      var id = found && Number(found[1])
      if (id) mark({ ticket_id: id }, _.where(items, { ticket_id: id, seen: false }))
    }
    var load = function () {
      if (!App.Session.get()) return
      api(
        'GET',
        'notices',
        null,
        function (answer) {
          items = answer.filter(text)
          var fresh = items.filter(function (item) {
            return known && !known[item.id] && !item.seen
          })
          known = known || {}
          items.forEach(function (item) {
            known[item.id] = true
          })
          fresh.reverse().forEach(function (item) {
            showNotice({
              url: url(item),
              html: text(item),
              title: $('<i>').html(text(item)).text(),
            })
          })
          if (fresh.length) App.OnlineNotification.play()
          draw()
          read()
        },
        function () {},
      )
    }
    var later = _.debounce(load, 1500)
    App.Event.bind('OnlineNotification::changed', later, 'hulas-notices')
    App.Event.bind('ws:login', later, 'hulas-notices')
    var widget = {
      el: el,
      user: App.Session.get('id'),
      draw: draw,
      shown: false,
      show: function () {
        widget.shown = true
        el.addClass('is-visible')
      },
      hide: function () {
        widget.shown = false
        el.removeClass('is-visible')
      },
    }
    el.on('click', function (e) {
      e.stopPropagation()
    })
    el.on('click', '.hd-notices a', widget.hide)
    el.on('click', '.js-read', function () {
      mark({}, _.where(items, { seen: false }))
    })
    el.on('click', '.js-sound', function () {
      var preferences = App.Session.get('preferences')
      var sound = _.extend({}, preferences.notification_sound, {
        enabled: !App.OnlineNotification.soundEnabled(),
      })
      preferences.notification_sound = sound
      App.Ajax.request({
        id: 'hulas-sound',
        type: 'PUT',
        url: App.Config.get('api_path') + '/users/preferences',
        data: JSON.stringify({ notification_sound: sound }),
        processData: true,
      })
      if (sound.enabled) App.OnlineNotification.play()
      draw()
    })
    $(window)
      .off('.hulas-notices')
      .on('click.hulas-notices', widget.hide)
      .on('hashchange.hulas-notices', read)
      .on('keydown.hulas-notices', function (e) {
        if (e.key === 'Escape') widget.hide()
      })
    draw()
    load()
    return widget
  }

  function installNotices() {
    var { soundFile } = App.OnlineNotification
    App.OnlineNotification.soundFile = function () {
      var chosen = App.Session.get('preferences')
      chosen = chosen && chosen.notification_sound && chosen.notification_sound.file
      return chosen ? soundFile.call(this) : 'Bell.mp3'
    }
    var { activityMessage } = App.Ticket.prototype
    App.Ticket.prototype.activityMessage = function (item) {
      var kind = item && item.meta && item.meta.hulas
      var owner = App.Ticket.exists(item && item.o_id) && App.Ticket.find(item.o_id).owner_id
      var name = item && item.created_by_id !== 1 && item.created_by
      return (
        (kind &&
          noticeText(
            kind,
            name ? name.displayName() : '',
            item.title,
            String(owner) === String(App.Session.get('id')),
          )) ||
        activityMessage.apply(this, arguments)
      )
    }
    App.OnlineNotificationContentWidget.prototype.notifyDesktop = showNotice
    // Without a first load, Zammad says nothing about the first notification after a page load.
    var { createContainer } = App.OnlineNotificationWidget.prototype
    App.OnlineNotificationWidget.prototype.createContainer = function () {
      createContainer.apply(this, arguments)
      if (App.Session.get() && !this.fetchedData) this.fetch()
    }
  }

  // The list opens when the mouse is on the bell. A click keeps it open.
  function addBell(navigation) {
    var logo = navigation.el.find('.search .logo')
    logo.removeClass('js-toggleNotifications').find('.js-notificationsCounter').remove()
    var agent = navigation.permissionCheck('ticket.agent')
    var notices = navigation.hulasNotices
    if (notices && notices.user !== App.Session.get('id')) {
      App.Event.unbindLevel('hulas-notices')
      notices.el.remove()
      navigation.hulasNotices = null
      navigation.el.find('.hd-bell').remove()
    }
    if (navigation.el.find('.hd-bell').length) return
    if (!agent && !navigation.permissionCheck(['ticket.customer', 'hulas_vendor'])) return
    var list = function () {
      return agent ? navigation.notificationWidget : navigation.hulasNotices
    }
    var open = function () {
      list().show()
      addAllow(list().el)
    }
    var hovered = false
    var timer
    var later = function (wait, todo) {
      clearTimeout(timer)
      timer = setTimeout(todo, wait)
    }
    var leave = function () {
      later(300, function () {
        if (hovered && list()) list().hide()
        hovered = false
      })
    }
    $(
      '<button type="button" class="hd-bell" title="Notifications"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 10a6 6 0 0 1 12 0c0 5 2 6 2 7H4c0-1 2-2 2-7M10 20.5h4"/></svg><span class="hd-bell-name">Notifications</span><span class="hd-bell-count js-notificationsCounter"></span></button>',
    )
      .insertBefore(navigation.el.find('.global-search-menu'))
      .on('click', function (e) {
        e.stopPropagation()
        clearTimeout(timer)
        if (!list().shown) open()
        else if (!hovered) list().hide()
        hovered = false
      })
      .on('pointerenter', function (e) {
        if (e.originalEvent.pointerType !== 'mouse') return
        later(150, function () {
          if (list().shown) return
          hovered = true
          open()
        })
      })
      .on('pointerleave', leave)
    $(document)
      .off('.hulas-bell')
      .on('mouseenter.hulas-bell', '.popover--notifications', function () {
        clearTimeout(timer)
      })
      .on('mouseleave.hulas-bell', '.popover--notifications', leave)
    if (agent) return
    if (navigation.hulasNotices) navigation.hulasNotices.draw()
    else navigation.hulasNotices = ownNotices(navigation)
  }

  // What each action of IT asks for.
  var HANDOVER = {
    sent: { head: 'Send to vendor', button: 'Send', label: 'What should the vendor do?' },
    message: { head: 'Write to vendor', button: 'Send', label: 'Message' },
    returned: { head: 'Not fixed', button: 'Send back', label: 'What is still wrong?' },
    recalled: {
      head: 'Take the ticket back',
      button: 'Take back',
      label: 'Reason, if you want to give one',
      optional: true,
    },
  }

  function personOptions(companies, companyId) {
    var company = companies.find(function (item) {
      return String(item.value) === String(companyId)
    })
    var people = company ? company.people : []
    return options(people, people.length === 1 ? people[0].value : '', 'Everyone at this vendor')
  }

  function handoverDialog(ticket, event, state, done) {
    var text = HANDOVER[event]
    class HandoverDialog extends App.ControllerModal {
      content() {
        var only = state.companies.length === 1 ? state.companies[0].value : ''
        var vendor =
          event === 'sent'
            ? '<label class="hd-field"><span>Vendor</span><select class="form-control" name="company_id" required>' +
              options(state.companies, only, 'Choose a vendor') +
              '</select></label>' +
              '<label class="hd-field"><span>Person</span><select class="form-control" name="person_id">' +
              personOptions(state.companies, only) +
              '</select></label>' +
              '<p class="hd-hint">This person gets the emails. Others at the same vendor can also open the ticket.</p>'
            : ''
        var share =
          event === 'sent'
            ? '<label class="hd-rule-check"><input type="checkbox" name="share_first" checked> Show the vendor the first message and its files</label>' +
              '<p class="hd-hint">The vendor also sees the title, the topic and how urgent it is. Nothing else from this ticket.</p>'
            : ''
        return (
          '<div class="hd-dialog">' +
          vendor +
          '<label class="hd-field"><span>' +
          text.label +
          '</span><textarea class="form-control" name="text" rows="5"' +
          (text.optional ? '' : ' required') +
          '></textarea></label>' +
          '<label class="hd-field"><span>Files</span><input type="file" name="files" multiple></label>' +
          share +
          '<p class="hd-error" role="alert"></p></div>'
        )
      }

      render() {
        super.render()
        var { el } = this
        el.find('[name=company_id]').on('change', function () {
          el.find('[name=person_id]').html(personOptions(state.companies, this.value))
        })
      }

      onSubmit(e) {
        var self = this
        var form = this.el.find('form')
        e.preventDefault()
        if (form[0].reportValidity && !form[0].reportValidity()) return
        var button = this.el.find('.js-submit').prop('disabled', true)
        var failed = function (message) {
          button.prop('disabled', false)
          self.el.find('.hd-error').text(message)
        }
        readFiles(form.find('[name=files]')[0]).then(
          function (files) {
            api(
              'POST',
              'handover/' + ticket.id,
              {
                event: event,
                text: form.find('[name=text]').val(),
                company_id: form.find('[name=company_id]').val(),
                person_id: form.find('[name=person_id]').val(),
                share_first: form.find('[name=share_first]').prop('checked'),
                files: files,
              },
              function (data) {
                self.close()
                done(data)
              },
              failed,
            )
          },
          function () {
            failed('A file could not be read. Please choose it again.')
          },
        )
      }
    }
    HandoverDialog.prototype.head = text.head
    HandoverDialog.prototype.buttonSubmit = text.button
    HandoverDialog.prototype.buttonClass = 'btn--primary'
    HandoverDialog.prototype.buttonCancel = 'Cancel'
    return new HandoverDialog({})
  }

  function handoverBar(state) {
    var button = function (event, label, primary) {
      return (
        '<button type="button" class="btn' +
        (primary ? ' btn--primary' : '') +
        '" data-handover="' +
        event +
        '">' +
        label +
        '</button>'
      )
    }
    var since = state.since ? ', ' + age(state.since).replace('Under', 'under') : ''
    var back =
      state.returned > 0
        ? '. Sent back ' + plural(state.returned, 'time').replace('1 time', 'once')
        : ''
    if (state.step === 'sent') {
      return (
        chip('With vendor', 'open') +
        '<span>With <b>' +
        esc(state.company) +
        '</b>' +
        esc((state.person ? ' (' + state.person + ')' : '') + since + back) +
        '</span>' +
        '<span class="hd-handover-buttons">' +
        button('message', 'Write to vendor') +
        button('recalled', 'Take back') +
        '</span>'
      )
    }
    if (state.step === 'fixed') {
      return (
        chip('Check the fix', 'new') +
        '<span><b>' +
        esc(state.company) +
        '</b> says it is fixed' +
        esc(back) +
        '. Please check it.</span>' +
        '<span class="hd-handover-buttons">' +
        button('returned', 'Not fixed') +
        button('accepted', 'It works, solve the ticket', true) +
        '</span>'
      )
    }
    if (!state.companies.length) {
      return (
        '<span>No vendor is ready yet. A vendor needs an active person with a company. ' +
        (App.User.current().permission('admin.user')
          ? '<a href="#manage/vendors">Add a vendor</a>'
          : 'Please ask an administrator.') +
        '</span><span class="hd-handover-buttons"><button type="button" class="btn" disabled>Send to vendor</button></span>'
      )
    }
    return (
      '<span>' +
      (state.step === 'done'
        ? '<b>' + esc(state.company) + '</b> worked on this.'
        : 'Need help from outside?') +
      '</span><span class="hd-handover-buttons">' +
      button('sent', 'Send to vendor') +
      '</span>'
    )
  }

  function showHandover(el, ticket) {
    var box = $('<div class="hd-handover" hidden></div>').appendTo(el.find('.hd-summary'))
    var state
    var show = function (data) {
      state = data
      var html = handoverBar(data)
      box.html(html).prop('hidden', !html)
      if (data.mailed === false) {
        notify('warning', 'Saved, but the vendor did not get an email. Please tell them yourself.')
      }
    }
    box.on('click', '[data-handover]', function () {
      var event = $(this).data('handover')
      if (HANDOVER[event]) {
        handoverDialog(ticket, event, state, show)
        return
      }
      var button = $(this).prop('disabled', true)
      api('POST', 'handover/' + ticket.id, { event: event }, show, function (message) {
        button.prop('disabled', false)
        notify('error', message)
      })
    })
    api('GET', 'handover/' + ticket.id, null, show, function () {})
  }

  function vendorMessage(message) {
    return (
      '<li class="hd-message' +
      (message.by_vendor ? ' is-mine' : '') +
      '"><div class="hd-message-head"><b>' +
      esc(message.name || 'The person who asked') +
      '</b>' +
      (message.event === 'message'
        ? ''
        : chip(message.event === 'sent' ? 'New for you' : VENDOR_EVENTS[message.event], 'step')) +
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
      '</li>'
    )
  }

  function vendorChips(ticket) {
    var step = ticket.step === 'sent' ? { label: 'To do', kind: 'open' } : VENDOR_STEPS[ticket.step]
    var label = ticket.step === 'fixed' ? 'IT checks it' : step.label
    return (
      chip(label, step.kind) +
      chip(ticket.severity, ticket.severity.toLowerCase()) +
      (ticket.stuck ? chip("Can't work", 'stuck') : '')
    )
  }

  function installVendorScreens() {
    class VendorScreen extends App.ControllerAppContent {
      constructor(params) {
        super(params)
        var self = this
        this.navupdate('#vendor')
        this.html(
          '<div class="hd main flex"><div class="hd-page"><p class="hd-empty">Loading…</p></div></div>',
        )
        this.load()
        this.timer = setInterval(function () {
          if (!document.body.contains(self.el[0]) || self.released) clearInterval(self.timer)
          else if (!document.hidden && !self.busy()) self.load()
        }, REFRESH)
      }

      release() {
        clearInterval(this.timer)
        this.released = true
      }

      busy() {
        return false
      }

      page(html) {
        if (!this.released)
          this.html('<div class="hd main flex"><div class="hd-page">' + html + '</div></div>')
      }
    }
    VendorScreen.requiredPermission = 'hulas_vendor'

    class VendorList extends VendorScreen {
      load() {
        var self = this
        api('GET', 'vendor/tickets', null, function (data) {
          var section = function (title, step, empty) {
            var rows = _.where(data.tickets, { step: step })
            if (!rows.length && !empty) return ''
            return (
              '<section class="hd-panel"><h2>' +
              title +
              (rows.length ? ' (' + rows.length + ')' : '') +
              '</h2>' +
              (rows.length
                ? '<ul class="hd-vendor-list">' +
                  rows
                    .map(function (ticket) {
                      return (
                        '<li><a href="#vendor/' +
                        ticket.id +
                        '"><span class="hd-card-line"><span>#' +
                        esc(ticket.number) +
                        '</span>' +
                        vendorChips(ticket) +
                        '<time>' +
                        esc(age(ticket.updated_at)) +
                        ' ago</time></span><b>' +
                        esc(ticket.title) +
                        '</b><span>' +
                        esc(
                          [ticket.topic, ticket.person && 'For ' + ticket.person]
                            .filter(Boolean)
                            .join(', '),
                        ) +
                        '</span></a></li>'
                      )
                    })
                    .join('') +
                  '</ul>'
                : '<p class="hd-empty">' + empty + '</p>') +
              '</section>'
            )
          }
          self.page(
            '<h1>Tickets for ' +
              esc(data.company || 'you') +
              '</h1>' +
              section('To do', 'sent', 'Nothing to do right now.') +
              section('IT checks it', 'fixed') +
              section('Done', 'done'),
          )
        })
      }
    }
    VendorList.prototype.title_text = 'Tickets'

    class VendorTicket extends VendorScreen {
      busy() {
        var form = this.$('.hd-reply')
        return (
          form.find('textarea').val() ||
          (form.find('[type=file]')[0] || { files: [] }).files.length > 0
        )
      }

      load() {
        var self = this
        api(
          'GET',
          'vendor/tickets/' + this.ticket_id,
          null,
          function (data) {
            self.show(data)
          },
          function (message, status) {
            if (status === 404) {
              self.page(
                '<h1>This ticket is not here</h1><p class="hd-empty">IT may have taken it back. <a href="#vendor">All tickets</a></p>',
              )
            }
          },
        )
      }

      show(data) {
        var self = this
        var open = data.step === 'sent'
        this.page(
          '<p><a href="#vendor">All tickets</a></p><h1>' +
            esc(data.title) +
            '</h1><div class="hd-vendor-facts"><span>#' +
            esc(data.number) +
            '</span>' +
            vendorChips(data) +
            '<span>' +
            esc(data.topic) +
            '</span>' +
            (data.person ? '<span>For ' + esc(data.person) + '</span>' : '') +
            '</div>' +
            '<ol class="hd-messages">' +
            data.messages.map(vendorMessage).join('') +
            '</ol>' +
            (data.step === 'done'
              ? '<p class="hd-empty">This ticket is done.</p>'
              : '<form class="hd-reply"><label class="hd-field"><span>Your message</span><textarea class="form-control" name="text" rows="5" required></textarea></label>' +
                '<label class="hd-field"><span>Files</span><input type="file" name="files" multiple></label>' +
                '<p class="hd-error" role="alert"></p><div class="hd-rule-foot"><button type="submit" class="btn" value="message">Send message</button>' +
                (open
                  ? '<button type="submit" class="btn btn--primary" value="fixed">Fixed</button>'
                  : '') +
                '</div>' +
                (open
                  ? '<p class="hd-hint">Choose Fixed when you are finished, and write what you changed. IT then checks it.</p>'
                  : '') +
                '</form>'),
        )
        this.$('.hd-message-body a').attr({ target: '_blank', rel: 'noopener noreferrer' })
        this.$('.hd-reply button').on('click', function () {
          self.fixed = this.value === 'fixed'
        })
        this.$('.hd-reply').on('submit', function (e) {
          e.preventDefault()
          self.send($(this))
        })
      }

      send(form) {
        var self = this
        var buttons = form.find('button').prop('disabled', true)
        var failed = function (message) {
          buttons.prop('disabled', false)
          form.find('.hd-error').text(message)
        }
        readFiles(form.find('[name=files]')[0]).then(
          function (files) {
            api(
              'POST',
              'vendor/tickets/' + self.ticket_id,
              { text: form.find('[name=text]').val(), fixed: self.fixed, files: files },
              function (data) {
                self.show(data)
                notify(
                  'success',
                  data.step === 'fixed' ? 'Thank you. IT checks it now.' : 'Message sent.',
                )
              },
              failed,
            )
          },
          function () {
            failed('A file could not be read. Please choose it again.')
          },
        )
      }
    }

    App.Config.set('vendor', VendorList, 'Routes')
    App.Config.set('vendor/:ticket_id', VendorTicket, 'Routes')
    App.Config.set(
      'HulasVendor',
      {
        prio: 900,
        parent: '',
        name: 'Tickets',
        target: '#vendor',
        permission: ['hulas_vendor'],
        class: 'overviews',
      },
      'NavBar',
    )

    // Messages that the vendor can read must not look like private notes.
    var Item = App.ArticleViewItem.prototype
    var renderItem = Item.render
    Item.render = function (article) {
      var result = renderItem.apply(this, arguments)
      var data = article.preferences && article.preferences.hulas_vendor
      if (data) {
        $('<div class="hd-vendor-label"></div>')
          .html(
            chip(VENDOR_EVENTS[data.event] || data.event, 'step') +
              ' <span>' +
              (data.by_vendor ? 'From ' : 'To ') +
              esc(data.company) +
              '. The vendor sees this, staff do not.</span>',
          )
          .prependTo(this.$('.textBubble').first())
      }
      return result
    }
  }

  function installVendorSettings() {
    class Vendors extends App.ControllerSubContent {
      constructor(params) {
        super(params)
        this.html('<div class="hd-rules"><p>Loading…</p></div>')
        this.request('GET', 'vendors')
      }

      request(type, path, data, message) {
        var self = this
        api(
          type,
          path,
          data,
          function (answer) {
            self.draw(answer)
            if (message) notify('success', message)
          },
          function (text) {
            self.$('button').prop('disabled', false)
            notify('error', text)
          },
        )
      }

      draw(data) {
        var self = this
        var field = function (name, label, type) {
          return (
            '<label><span>' +
            label +
            '</span><input class="form-control" name="' +
            name +
            '" type="' +
            (type || 'text') +
            '" required' +
            (name === 'company' ? ' list="hd-companies"' : '') +
            '></label>'
          )
        }
        this.html(
          '<div class="hd-rules"><h1>Vendors</h1>' +
            '<p>Outside companies that help IT, for example the SAP provider. IT sends them single tickets with the button "Send to vendor". They see only those tickets.</p>' +
            (data.people.length
              ? '<table class="hd-table hd-people"><thead><tr><th>Company</th><th>Name</th><th>Email</th><th>Last sign-in</th><th></th></tr></thead><tbody>' +
                data.people
                  .map(function (person) {
                    return (
                      '<tr' +
                      (person.active ? '' : ' class="is-off"') +
                      '><td>' +
                      (person.company
                        ? esc(person.company)
                        : '<span class="hd-error">No company. Set the organization under Users.</span>') +
                      '</td><td>' +
                      esc(person.name) +
                      '</td><td>' +
                      esc(person.email) +
                      '</td><td>' +
                      esc(
                        person.last_login ? App.i18n.translateDate(person.last_login) : 'Not yet',
                      ) +
                      '</td><td><button type="button" class="btn btn--text js-active" data-id="' +
                      person.id +
                      '" data-active="' +
                      !person.active +
                      '">' +
                      (person.active ? 'Block' : 'Allow again') +
                      '</button></td></tr>'
                    )
                  })
                  .join('') +
                '</tbody></table>'
              : '<p>No vendor yet. Add the first person below.</p>') +
            '<form class="hd-rule js-person"><h2>Add a person</h2>' +
            field('company', 'Company') +
            field('firstname', 'First name') +
            field('lastname', 'Last name') +
            field('email', 'Email', 'email') +
            '<datalist id="hd-companies">' +
            _.uniq(_.pluck(data.people, 'company'))
              .map(function (name) {
                return '<option value="' + esc(name) + '">'
              })
              .join('') +
            '</datalist><div class="hd-rule-buttons"><button type="submit" class="btn btn--primary">Add and invite by email</button></div></form>' +
            '<form class="hd-remind js-days"><label>Remind a vendor who does not answer every <input class="form-control" type="number" name="days" min="0" max="30" required value="' +
            esc(data.days) +
            '"> days</label><button type="submit" class="btn">Save</button></form><p>0 means no reminders.</p></div>',
        )
        this.$('.js-active').on('click', function () {
          $(this).prop('disabled', true)
          self.request('PUT', 'vendors/' + $(this).data('id'), { active: $(this).data('active') })
        })
        this.$('.js-person').on('submit', function (e) {
          e.preventDefault()
          var values = {}
          $(this)
            .serializeArray()
            .forEach(function (item) {
              values[item.name] = item.value
            })
          $(this).find('button').prop('disabled', true)
          self.request('POST', 'vendors', values, 'Added. The invitation is on its way.')
        })
        this.$('.js-days').on('submit', function (e) {
          e.preventDefault()
          self.request('PUT', 'vendors', { days: $(this).find('[name=days]').val() }, 'Saved.')
        })
      }
    }
    Vendors.requiredPermission = 'admin.user'
    Vendors.prototype.header = 'Vendors'

    App.Config.set(
      'HulasVendors',
      {
        prio: 1,
        name: 'Vendors',
        parent: '#manage',
        target: '#manage/vendors',
        controller: Vendors,
        permission: ['admin.user'],
      },
      'NavBarAdmin',
    )
  }

  // Which words give a new ticket its topic, and who gets it.
  function installTicketRules() {
    class TicketRules extends App.ControllerSubContent {
      constructor(params) {
        super(params)
        this.html('<div class="hd-rules"><p>Loading…</p></div>')
        this.request('GET')
      }

      request(type, rules) {
        var self = this
        this.ajax({
          id: 'hulas_ticket_rules',
          type: type,
          url: this.apiPath + '/hulas/ticket_rules',
          data: rules && JSON.stringify({ rules: rules }),
          processData: true,
          success: function (data) {
            self.data = data
            self.draw()
            if (rules) self.notify({ type: 'success', msg: 'Ticket rules saved.' })
          },
          error: function (xhr) {
            var answer = xhr.responseJSON || {}
            self.$('.js-save').prop('disabled', false)
            self.notify({
              type: 'error',
              msg: answer.error_human || answer.error || 'This did not work. Please try again.',
            })
          },
        })
      }

      row(rule) {
        return (
          '<li class="hd-rule">' +
          '<label class="hd-rule-words"><span>Words in the ticket</span><textarea class="form-control" name="words" rows="2" placeholder="printer, toner, scanner">' +
          esc((rule.words || []).join(', ')) +
          '</textarea></label>' +
          '<label><span>Topic</span><select class="form-control" name="topic">' +
          options(this.data.topics, rule.topic, 'Choose a topic') +
          '</select></label>' +
          '<label><span>Give it to</span><select class="form-control" name="owner_id">' +
          options(this.data.people, rule.owner_id, 'Fewest open tickets') +
          '</select></label>' +
          '<label class="hd-rule-check"><input type="checkbox" name="subject_only"' +
          (rule.subject_only ? ' checked' : '') +
          '> Look only in the subject</label>' +
          '<div class="hd-rule-buttons"><button type="button" class="btn btn--text js-up">Move up</button>' +
          '<button type="button" class="btn btn--text js-remove">Remove</button></div>' +
          '</li>'
        )
      }

      draw() {
        var self = this
        this.html(
          '<div class="hd-rules">' +
            '<h1>Ticket rules</h1>' +
            '<p>A new ticket without a topic is compared with these rules from top to bottom. The first rule with one of its words wins. ' +
            'If somebody already chose a topic, the rule of that topic only chooses the person.</p>' +
            '<p>Tickets that fit no rule go to the person with the fewest open tickets. So do tickets for somebody who is out of office.</p>' +
            '<ol class="hd-rule-list">' +
            this.data.rules
              .map(function (rule) {
                return self.row(rule)
              })
              .join('') +
            '</ol>' +
            '<div class="hd-rule-foot"><button type="button" class="btn js-add">Add a rule</button>' +
            '<button type="button" class="btn btn--primary js-save">Save</button></div>' +
            '<p class="hd-rule-note">Topics are the choices of the form field "What do you need help with?". Change them under <a href="#system/object_manager">Objects</a>.</p>' +
            '</div>',
        )
        this.el
          .off('.rules')
          .on('click.rules', '.js-add', function () {
            self.$('.hd-rule-list').append(self.row({}))
            self.$('.hd-rule textarea').last().trigger('focus')
          })
          .on('click.rules', '.js-remove', function () {
            $(this).closest('.hd-rule').remove()
          })
          .on('click.rules', '.js-up', function () {
            var rule = $(this).closest('.hd-rule')
            rule.prev().before(rule)
            $(this).trigger('focus')
          })
          .on('click.rules', '.js-save', function () {
            $(this).prop('disabled', true)
            self.request('PUT', self.read())
          })
      }

      read() {
        return this.$('.hd-rule')
          .map(function () {
            var field = function (name) {
              return $(this).find('[name="' + name + '"]')
            }.bind(this)
            return {
              words: field('words').val(),
              topic: field('topic').val(),
              owner_id: field('owner_id').val(),
              subject_only: field('subject_only').prop('checked'),
            }
          })
          .get()
      }
    }
    TicketRules.requiredPermission = 'admin.trigger'
    TicketRules.prototype.header = 'Ticket rules'

    App.Config.set(
      'TicketRules',
      {
        prio: 1,
        name: 'Ticket rules',
        parent: '#manage',
        target: '#manage/ticket_rules',
        controller: TicketRules,
        permission: ['admin.trigger'],
      },
      'NavBarAdmin',
    )
  }

  function installSettingsMenu() {
    var items = App.Config.get('NavBarAdmin')
    var hints = {}
    var place = function (key, target, prio, hint) {
      if (!items[key]) return
      items[key].parent = target
      items[key].prio = prio
      hints[items[key].target] = hint || ''
    }
    _.each(_.keys(items), function (key) {
      if (items[key].controller) items[key].parent = '#hd-advanced'
      else delete items[key]
    })
    SETTINGS.concat([['Advanced', []]]).forEach(function (group, index) {
      var target = '#hd-' + group[0].toLowerCase().replace(' ', '-')
      App.Config.set(
        'Hulas' + index,
        { prio: index, name: group[0], target: target, permission: ['admin.*'] },
        'NavBarAdmin',
      )
      group[1].forEach(function (item, position) {
        place(item[0], target, position, item[1])
      })
    })

    var view = 'app/views/generic/navbar_level2/navbar'
    var original = window.JST[view]
    window.JST[view] = function (params) {
      if (params.className !== 'NavBarAdmin') return original.apply(this, arguments)

      var groups = _.filter(params.groups, function (group) {
        return !_.isEmpty(_.reject(group.items, 'hidden'))
      })
      return (
        '<h2>System settings</h2>' +
        '<input type="search" class="form-control hd-find" placeholder="Find a setting" aria-label="Find a setting">' +
        groups
          .map(function (group) {
            var links = _.map(group.items, function (item) {
              var hint = hints[item.target]
              return (
                '<li class="' +
                (item.active ? 'active ' : '') +
                (item.hidden ? 'hidden' : '') +
                '"><a href="' +
                esc(item.target) +
                '">' +
                '<span>' +
                esc(App.i18n.translatePlain(item.name)) +
                '</span>' +
                (hint ? '<small>' + esc(hint) + '</small>' : '') +
                '</a></li>'
              )
            }).join('')
            var list = '<ul class="nav nav-pills nav-stacked">' + links + '</ul>'
            return group.target === '#hd-advanced'
              ? '<details class="hd-setting-group"><summary>' +
                  esc(group.name) +
                  '</summary>' +
                  list +
                  '</details>'
              : '<section class="hd-setting-group"><h3>' +
                  esc(group.name) +
                  '</h3>' +
                  list +
                  '</section>'
          })
          .join('') +
        '<p class="hd-none">No setting with this name.</p>'
      )
    }

    var update = App.ControllerNavSidebar.prototype.updateNavigation
    App.ControllerNavSidebar.prototype.updateNavigation = function () {
      var result = update.apply(this, arguments)
      this.$('.NavBarAdmin .active').closest('details').prop('open', true)
      return result
    }

    $(document)
      .on('input', '.hd-find', function () {
        var words = this.value.trim().toLowerCase()
        var menu = $(this).parent()
        menu.find('.hd-setting-group li').each(function () {
          $(this).toggleClass('is-out', this.textContent.toLowerCase().indexOf(words) < 0)
        })
        menu.find('.hd-setting-group').each(function () {
          var group = $(this)
          group.toggle(group.find('li:not(.is-out):not(.hidden)').length > 0)
          if (group.is('details')) group.prop('open', !!words || group.find('.active').length > 0)
        })
        menu.find('.hd-none').toggle(menu.find('li:not(.is-out):not(.hidden)').length === 0)
      })
      .on('keydown', '.hd-find', function (e) {
        var first = $(this).parent().find('li:not(.is-out):not(.hidden) a')[0]
        if (e.key === 'Enter' && this.value.trim() && first) first.click()
      })
  }

  function install() {
    if (App.TicketOverviewTable) installListFilters()

    App.Dashboard.prototype.render = function () {
      if (this.hulas) this.hulas.release()
      if (!App.Config.get('dashboard')) {
        this.html('')
        return
      }
      this.html('<div class="hd main flex"></div>')
      this.hulas = new Dashboard(this.el.find('.hd'))
    }
    // The introduction tour points at widgets that this dashboard replaces.
    App.Dashboard.prototype.mayBeClues = function () {}

    installNotices()
    installAnydesk()
    var Navigation = App.Config.get('aaa_navigation', 'Plugins')
    if (Navigation) {
      var { renderMenu } = Navigation.prototype
      Navigation.prototype.renderMenu = function () {
        var result = renderMenu.apply(this, arguments)
        var agent = this.permissionCheck('ticket.agent')
        $('body').toggleClass('hd-agent', Boolean(agent)).toggleClass('hd-vendor', isVendor())
        App.Config.set('default_controller', isVendor() ? '#vendor' : undefined)
        if (
          agent ||
          (this.permissionCheck('ticket.customer') && App.Config.get('customer_ticket_create'))
        ) {
          this.el
            .find('.js-menu')
            .prepend(
              '<a class="hd-new" href="' +
                (agent ? '#ticket/create' : '#customer_ticket_new') +
                '">' +
                App.Utils.icon('plus') +
                '<span>New ticket</span></a>',
            )
        }
        if (!this.el.find('.hd-name').length) {
          this.el
            .find('.search .logo')
            .after($('<span class="hd-name"></span>').text(App.Config.get('product_name')))
          this.el
            .find('#global-search')
            .attr({ placeholder: 'Search tickets', 'aria-label': 'Search tickets' })
        }
        addBell(this)
        if (
          !this.el.find('.hd-tickets').length &&
          this.permissionCheck(['ticket.agent', 'ticket.customer'])
        ) {
          this.el.find('.js-menu').after('<h2 class="hd-tickets">Tickets</h2>')
        }
        return result
      }
      var { renderPersonal } = Navigation.prototype
      Navigation.prototype.renderPersonal = function () {
        var result = renderPersonal.apply(this, arguments)
        var user = App.User.current()
        if (user) {
          var role = 'Employee'
          if (isVendor()) role = 'Vendor'
          if (this.permissionCheck('ticket.agent')) role = 'IT support'
          if (this.permissionCheck('admin')) role = 'Administrator'
          $('<span class="hd-account"></span>')
            .append($('<b></b>').text(user.displayName()), $('<small></small>').text(role))
            .insertAfter(this.el.find('.user-menu .js-avatar'))
        }
        this.el.find('.user-menu > .settings > a').each(function () {
          $('<span class="hd-link"></span>').text(this.title).appendTo(this)
        })
        return result
      }
      // The side list already shows opened tickets, and the other links lead to Zammad's own pages.
      Navigation.prototype.recentViewNavbarItemsRebuild = function () {}
      var personal = App.Config.get('NavBarRight')
      delete personal.admin_docs
      delete personal.agent_docs
      delete personal.KeyboardShortcuts
      personal.Profile.name = 'My settings'
      personal.Admin.name = 'System settings'
      App.Config.get('TicketOverview', 'NavBar').name = 'Ticket Overviews'
    }

    installTicketRules()
    installVendorScreens()
    installVendorSettings()
    installSettingsMenu()
    if (window.HulasBoard) {
      window.HulasBoard({
        App: App,
        esc: esc,
        chip: chip,
        api: api,
        notify: notify,
        options: options,
        plural: plural,
        trim: trim,
        age: age,
        duration: duration,
        isoDate: isoDate,
        bucketLabel: bucketLabel,
        handoverDialog: handoverDialog,
        anydesk: anydesk,
        viewSwitch: viewSwitch,
      })
    }

    // Newest ticket first in the side list. Ticket ids grow with time; unsaved new tickets stay on top.
    var newest = function (link) {
      var id = /^Ticket-(\d+)$/.exec($(link).data('key'))
      return id ? -Number(id[1]) : -Infinity
    }
    App.TaskbarWidget.prototype.onRenderEnd = function () {
      // Moving cards by hand would be undone here.
      if (this.el.data('ui-sortable')) this.el.sortable('option', 'cancel', 'a')
      var links = this.el.children('a').get()
      var sorted = _.sortBy(links, newest)
      if (!_.isEqual(_.map(links, newest), _.map(sorted, newest))) this.el.append(sorted)
    }

    // Only administrators may delete; the server checks this too.
    var TicketSidebar = App.Config.get('100-TicketEdit', 'TicketZoomSidebar').prototype
    var { sidebarItem } = TicketSidebar
    TicketSidebar.sidebarItem = function () {
      var item = sidebarItem.apply(this, arguments)
      if (item && item.sidebarActions && this.permissionCheck('admin')) {
        item.sidebarActions.push({
          title: 'Delete ticket',
          name: 'ticket-delete',
          callback: confirmDelete.bind(null, this),
        })
      }
      return item
    }

    // The side list shows each ticket as a small card.
    var zoomMeta = App.TicketZoom.prototype.meta
    App.TicketZoom.prototype.meta = function () {
      var meta = zoomMeta.apply(this, arguments)
      if (this.ticket_id && App.Ticket.exists(this.ticket_id)) {
        meta.card = facts(App.Ticket.findNative(this.ticket_id))
      }
      return meta
    }
    var TASK_ITEM = 'app/views/widget/task_item'
    var taskItem = window.JST[TASK_ITEM]
    window.JST[TASK_ITEM] = function (params) {
      var html = taskItem.apply(this, arguments)
      var { card } = params.item.meta
      if (!card) return html

      var row = $('<div>').html(html)
      row.children('a').addClass('hd-ticket')
      row
        .find('.nav-tab-name')
        .removeClass('u-textTruncate')
        .html(
          '<span class="hd-card"><span class="hd-card-line"><span>#' +
            esc(card.number) +
            '</span>' +
            chip(card.state, card.step) +
            '<time>' +
            esc(card.date) +
            '</time></span><span class="hd-card-title">' +
            esc(card.title) +
            '</span><span class="hd-card-line">' +
            (card.agent ? chip(card.severity, card.severity.toLowerCase()) : '') +
            (card.stuck ? chip("Can't work", 'stuck') : '') +
            '<span>' +
            esc(card.topic) +
            '</span></span></span>',
        )
      return row.html()
    }

    // Number, progress and details above the conversation.
    var Meta = App.TicketZoomMeta.prototype
    Meta.observe = $.extend({}, Meta.observe, {
      title: true,
      state_id: true,
      priority_id: true,
      owner_id: true,
      customer_id: true,
      help_topic: true,
      sap_area: true,
      can_work: true,
      vendor_step: true,
      blocked_reason: true,
    })
    var renderMeta = Meta.render
    Meta.render = function (ticket) {
      var result = renderMeta.apply(this, arguments)
      this.el.append(summary(ticket))
      if (ticket.currentView() !== 'customer' && ticket.editable()) showHandover(this.el, ticket)
      this.el.find('.hd-take').on('click', function () {
        $(this).prop('disabled', true)
        $(this).closest('.content').find('.hd-actions [data-action="Take it"]').trigger('click')
      })
      return result
    }

    // Actions by the system itself showed Zammad's bird.
    window.JST['app/views/avatar_system'] = function (params) {
      return '<span class="avatar hd-system ' + esc((params && params.cssClass) || '') + '"></span>'
    }

    // White unless somebody chooses dark mode for themselves.
    var Theme = App.Config.get('theme', 'Plugins')
    Theme.prototype.auto = function () {
      return 'light'
    }

    var BUTTONS = ['Take it', 'Waiting for user', 'Solved']
    var Bar = App.TicketZoomAttributeBar
    if (Bar) {
      var renderBar = Bar.prototype.render
      Bar.prototype.render = function () {
        var result = renderBar.apply(this, arguments)
        var self = this
        var ticket = App.Ticket.findNative(this.ticket.id) || this.ticket

        if (ticket.currentView() === 'customer') {
          this.el.find('.js-submit span').text('Send')
          return result
        }
        if (!ticket.editable()) return result

        var state = App.TicketState.findNative(ticket.state_id)
        var closed = state && state.name === 'closed'
        var box = $('<div class="hd-actions"></div>')
        BUTTONS.forEach(function (name) {
          var macro = _.find(self.possibleMacros, function (item) {
            return item.name === name
          })
          if (!macro) return
          if (closed && name !== 'Take it') return
          $('<button type="button" class="btn"></button>')
            .attr('data-action', name)
            .text(name)
            .on('click', function (e) {
              self.macroCallback(e, macro)
            })
            .appendTo(box)
        })
        this.el.children('.flex').first().after(box)
        return result
      }
    }
  }

  document.documentElement.dataset.theme = 'light'

  // Loaded before Zammad's own script. Zammad may start as soon as that script has run,
  // so the changes are applied at the moment it calls App.Run.
  Object.defineProperty(window, 'App', {
    configurable: true,
    get: function () {
      return App
    },
    set: function (value) {
      var Run
      App = value
      Object.defineProperty(App, 'Run', {
        configurable: true,
        get: function () {
          return Run
        },
        set: function (Original) {
          Run = function () {
            try {
              install()
            } catch (error) {
              console.error('Hulas add-on could not start', error)
            }
            return new Original()
          }
        },
      })
    },
  })
})()
