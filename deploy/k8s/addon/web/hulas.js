// Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

// Hulas dashboard and ticket buttons, on top of Zammad's own interface.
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
    if (minutes < 1) return __('Under 1 min')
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
    var presets = PRESETS.concat([{ key: 'custom', label: __('Choose dates') }])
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
      '<h1>IT support</h1>' +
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
    App.Event.bind(__('Ticket:create Ticket:update'), this.onTicket, 'hulas-dashboard')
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
          .text(detail || __('Could not load the numbers. Trying again in a minute.'))
      },
    })
  }

  Dashboard.prototype.render = function (data) {
    var focused = this.el.find('.hd-body :focus')
    var restore = focused.length
      ? { filter: focused.data('filter'), value: focused.data('value') }
      : null

    this.fillSelect('priority_id', __('All severities'), data.options.severity)
    this.fillSelect('help_topic', __('All topics'), data.options.topics)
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
          '</div>' +
          '<div class="hd-side">' +
          this.bars('Severity', data.severity, 'priority_id', 'hd-bars--severity') +
          this.bars(__('Help topic'), data.topics, 'help_topic') +
          this.bars(__('Part of SAP'), data.areas) +
          this.team(data.team) +
          '</div></div>',
      )
    var now = new Date()
    this.el
      .find('.hd-updated')
      .removeClass('is-error')
      .text(__('Updated ') + pad(now.getHours()) + ':' + pad(now.getMinutes()))

    if (restore && restore.filter) {
      this.el
        .find('[data-filter="' + restore.filter + '"]')
        .filter(function () {
          return $(this).data('value') === restore.value
        })
        .trigger('focus')
    }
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
      { value: now.unassigned, label: __('Not assigned'), href: '#ticket/view/all_unassigned' },
      { value: now.stuck, label: __("Can't work"), alert: now.stuck > 0 },
      { value: now.mine, label: 'Mine', href: '#ticket/view/my_assigned' },
      { value: now.oldest_at ? age(now.oldest_at) : '–', label: __('Oldest open') },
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
        label: __('Typical first reply'),
        value: duration(current.reply_minutes),
        before: duration(previous.reply_minutes),
      },
      {
        label: __('Typical time to solve'),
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
        var label =
          (series.unit === 'week' ? __('Week of ') : '') + bucketLabel(bucket.at, series.unit)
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
        esc((series.unit === 'week' ? __('Week of ') : '') + bucketLabel(bucket.at, series.unit)) +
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
        button.prop('disabled', false).text(__('Take it'))
        self.el
          .find('.hd-updated')
          .addClass('is-error')
          .text(__('Could not take the ticket. Please try again.'))
      },
    })
  }

  function install() {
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

    var Navigation = App.Config.get('aaa_navigation', 'Plugins')
    if (Navigation) {
      var { renderMenu } = Navigation.prototype
      Navigation.prototype.renderMenu = function () {
        var result = renderMenu.apply(this, arguments)
        var agent = this.permissionCheck('ticket.agent')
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
            .attr({ placeholder: __('Search tickets'), 'aria-label': __('Search tickets') })
        }
        if (
          !this.el.find('.hd-tickets').length &&
          this.permissionCheck(['ticket.agent', 'ticket.customer'])
        ) {
          this.el.find('.js-menu').after('<h2 class="hd-tickets">Tickets</h2>')
        }
        return result
      }
      App.Config.get('TicketOverview', 'NavBar').name = __('Ticket Overviews')
    }

    // The side list shows each ticket's severity and state below its title.
    var zoomMeta = App.TicketZoom.prototype.meta
    App.TicketZoom.prototype.meta = function () {
      var meta = zoomMeta.apply(this, arguments)
      var ticket =
        this.ticket_id && App.Ticket.exists(this.ticket_id) && App.Ticket.findNative(this.ticket_id)
      var priority = ticket && App.TicketPriority.findNative(ticket.priority_id)
      var state = ticket && App.TicketState.findNative(ticket.state_id)
      if (!priority || !state || !App.User.current().permission('ticket.agent')) return meta

      var severity = priority.name.replace(/^\d+\s+/, '')
      meta.severity = severity.charAt(0).toUpperCase() + severity.slice(1)
      meta.details =
        state.name + (ticket.can_work === 'no' && meta.iconClass !== 'closed' ? ", can't work" : '')
      return meta
    }
    var TASK_ITEM = 'app/views/widget/task_item'
    var taskItem = window.JST[TASK_ITEM]
    window.JST[TASK_ITEM] = function (params) {
      var html = taskItem.apply(this, arguments)
      var { meta } = params.item
      if (!meta.severity) return html

      var row = $('<div>').html(html)
      row.children('a').addClass('hd-ticket hd-ticket--' + meta.severity.toLowerCase())
      row
        .find('.nav-tab-name')
        .append('<small><b>' + esc(meta.severity) + '</b> ' + esc(meta.details) + '</small>')
      return row.html()
    }

    var BUTTONS = [__('Take it'), __('Waiting for user'), 'Solved']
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
          if (name === 'Take it' && ticket.owner_id === App.Session.get('id')) return
          if (closed && name !== __('Take it')) return
          $('<button type="button" class="btn"></button>')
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
