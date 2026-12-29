import { Controller } from "@hotwired/stimulus"
import Highcharts from "highcharts"
import "highcharts/modules/annotations"
import { commonOptions } from "controllers/shot_chart_helpers"
import { deepMerge, isObject } from "helpers/object_helpers"

export default class extends Controller {
  static targets = ["shotChart", "temperatureChart", "compareRange", "compareReset"]
  static values = { shotData: Array, shotStages: Array, temperatureData: Array, comparisonData: Object }

  connect() {
    this.charts = []
    this.syncedElements = []
    this.syncMouse = this.syncMouse.bind(this)
    this.mouseLeave = this.mouseLeave.bind(this)
    this.handleColorSchemeChange = this.handleColorSchemeChange.bind(this)
    this.initializeCharts()

    this.colorSchemeMedia = window.matchMedia("(prefers-color-scheme: dark)")
    this.colorSchemeMedia.addEventListener("change", this.handleColorSchemeChange)
  }

  disconnect() {
    this.colorSchemeMedia?.removeEventListener("change", this.handleColorSchemeChange)
    this.detachMouseSyncEvents()
    this.destroyCharts()
  }

  initializeCharts() {
    this.destroyCharts()
    this.shotStagesNormalized = this.shotStagesValue.map(x => ({ ...x, id: String(x.value) }))

    if (this.hasShotChartTarget && this.shotDataValue.length) {
      const chart = this.drawShotChart(this.shotChartTarget)
      this.charts.push(chart)
      this.syncMouseEvents(this.shotChartTarget)
    }

    if (this.hasTemperatureChartTarget && this.temperatureDataValue.length) {
      const chart = this.drawTemperatureChart(this.temperatureChartTarget)
      this.charts.push(chart)
      this.syncMouseEvents(this.temperatureChartTarget)
    }

    if (this.shotStagesNormalized.length > 0) {
      this.drawShotStages()
    }
  }

  destroyCharts() {
    this.charts.forEach(chart => {
      chart.destroy()
    })
    this.charts = []
  }

  syncMouseEvents(element) {
    if (this.syncedElements.includes(element)) return
    element.addEventListener("mousemove", this.syncMouse)
    element.addEventListener("touchstart", this.syncMouse)
    element.addEventListener("touchmove", this.syncMouse)
    element.addEventListener("mouseleave", this.mouseLeave)
    this.syncedElements.push(element)
  }

  detachMouseSyncEvents() {
    this.syncedElements.forEach(element => {
      element.removeEventListener("mousemove", this.syncMouse)
      element.removeEventListener("touchstart", this.syncMouse)
      element.removeEventListener("touchmove", this.syncMouse)
      element.removeEventListener("mouseleave", this.mouseLeave)
    })
    this.syncedElements = []
  }

  syncMouse(e) {
    const sourceChart = this.charts.find(chart => chart?.renderTo === e.currentTarget)
    if (!isObject(sourceChart)) return

    const sourceHoverPoint = this.findPointFromEvent(sourceChart, e)
    if (!isObject(sourceHoverPoint)) return

    this.charts.forEach(chart => {
      if (!isObject(chart) || this.element !== chart.renderTo?.closest("[data-controller~='shot-charts']")) return

      const hoverPoints = this.findHoverPointsAtX(chart, sourceHoverPoint.x)

      if (hoverPoints.length) {
        chart.tooltip.refresh(hoverPoints)
        chart.xAxis[0].drawCrosshair(null, hoverPoints[0])
      } else {
        chart.tooltip.hide()
        chart.xAxis[0].hideCrosshair()
      }
    })
  }

  mouseLeave() {
    this.charts.forEach(chart => {
      if (!isObject(chart)) return

      chart.tooltip.hide()
      chart.xAxis[0].hideCrosshair()
    })
  }

  findPointFromEvent(chart, e) {
    const normalizedEvent = chart.pointer.normalize(e)
    if (!isObject(normalizedEvent)) return

    return this.nearestPoint(
      chart.series.filter(s => s.visible && s.searchPoint).map(s => s.searchPoint(normalizedEvent, true)),
      point => Math.abs(point.plotX + chart.plotLeft - normalizedEvent.chartX)
    )
  }

  findHoverPointsAtX(chart, x) {
    const anchorPoint = this.nearestPoint(this.visiblePoints(chart), point => Math.abs(point.x - x))
    if (!isObject(anchorPoint)) return []

    return chart.series
      .filter(s => s.visible)
      .flatMap(s => {
        const point = s.points.find(p => p.x === anchorPoint.x && !p.isNull)
        return isObject(point) ? [point] : []
      })
  }

  visiblePoints(chart) {
    return chart.series.filter(s => s.visible).flatMap(s => s.points.filter(point => !point.isNull))
  }

  nearestPoint(points, distanceFn) {
    return points.filter(isObject).reduce((nearestPoint, point) => {
      if (!isObject(nearestPoint)) return point

      return distanceFn(point) < distanceFn(nearestPoint) ? point : nearestPoint
    }, null)
  }

  extractStages(field, timings) {
    for (const fieldData of this.shotDataValue) {
      if (fieldData.name === field) {
        return timings.map(time => new Map(fieldData.data).get(time))
      }
    }
    return timings.map(() => 0)
  }

  setupInCupAnnotations(chart) {
    const weightColor = chart.series.find(x => x.name === "Weight Flow")?.color
    if (!weightColor) return
    const timings = this.shotStagesNormalized.map(x => x.value)
    const weightFlow = this.extractStages("Weight Flow", timings)
    const weight = this.extractStages("Weight", timings)

    let labels = []
    timings.forEach((timing, index) => {
      const inCup = weight[index]
      if (inCup > 0) {
        labels.push({
          text: `${inCup}g`,
          point: { x: timing, y: weightFlow[index], xAxis: 0, yAxis: 0 },
          y: -30,
          x: -30,
          allowOverlap: true,
          style: { color: weightColor },
          borderColor: weightColor
        })
      }
    })

    chart.inCupAnnotation = chart.addAnnotation({
      draggable: false,
      labels: labels,
      labelOptions: { shape: "connector" }
    })

    chart.annotationButton = chart.renderer.text('<button class="highcharts-no-tooltip inline-flex cursor-pointer rounded border border-neutral-300 bg-white px-2 py-1 text-xs font-medium text-neutral-700 shadow-sm hover:bg-neutral-50 dark:border-neutral-600 dark:bg-neutral-800 dark:text-neutral-300 dark:hover:bg-neutral-900">Hide annotations</button>', 50, 35, true).attr({ zIndex: 3 }).add()
    chart.annotationVisible = true
    const toggleButton = chart.annotationButton.element.querySelector("button")
    if (!toggleButton) return

    chart.annotationToggleHandler = () => {
      if (!chart.annotations || !chart.annotations[0] || !chart.annotations[0].graphic) return

      if (chart.annotationVisible) {
        chart.controller.destroyShotStages()
        chart.annotations[0].graphic.hide()
        chart.annotationVisible = false
        toggleButton.textContent = "Show annotations"
      } else {
        chart.controller.drawShotStages()
        chart.annotations[0].graphic.show()
        chart.annotationVisible = true
        toggleButton.textContent = "Hide annotations"
      }
    }

    toggleButton.addEventListener("click", chart.annotationToggleHandler)
  }

  updateInCupVisibility(chart) {
    const weightFlowSeries = chart.series.filter(x => x.name === "Weight Flow" && x.visible)
    const isVisible = weightFlowSeries.length > 0
    const annotation = chart.inCupAnnotation

    if (annotation && !isVisible) {
      chart.removeAnnotation(annotation)
      chart.inCupAnnotation = null
      chart.annotationVisible = false
      if (chart.annotationButton) {
        const toggleButton = chart.annotationButton.element.querySelector("button")
        if (toggleButton && chart.annotationToggleHandler) {
          toggleButton.removeEventListener("click", chart.annotationToggleHandler)
        }
        chart.annotationButton.destroy()
        chart.annotationButton = null
        chart.annotationToggleHandler = null
      }
    } else if (this.shotStagesNormalized.length > 0 && !annotation && isVisible) {
      this.setupInCupAnnotations(chart)
    }
  }

  drawShotChart(element) {
    const hasSecondaryAxis = this.shotDataValue.some(series => series.yAxis === 1)
    const custom = {
      chart: {
        alignThresholds: hasSecondaryAxis,
        height: 650,
        events: { redraw: e => this.updateInCupVisibility(e.target) }
      },
      plotOptions: { series: { threshold: 0 } },
      series: this.shotDataValue
    }

    let options = deepMerge(commonOptions(), custom)
    if (hasSecondaryAxis) {
      const primaryAxis = options.yAxis
      options.yAxis = [
        primaryAxis,
        {
          ...primaryAxis,
          opposite: true,
          gridLineWidth: 0
        }
      ]
    }
    const chart = Highcharts.chart(element, options)
    chart.controller = this
    if (this.shotStagesNormalized.length > 0) {
      this.setupInCupAnnotations(chart)
    }
    return chart
  }

  drawShotStages() {
    this.charts.forEach(chart => {
      if (isObject(chart)) {
        this.shotStagesNormalized.forEach(x => {
          chart.xAxis[0].addPlotLine(x)
        })
      }
    })
  }

  destroyShotStages() {
    this.charts.forEach(chart => {
      if (isObject(chart)) {
        while (chart.xAxis[0].plotLinesAndBands.length > 0) {
          chart.xAxis[0].plotLinesAndBands.forEach(plotLine => {
            chart.xAxis[0].removePlotLine(plotLine.id)
          })
        }
      }
    })
  }

  drawTemperatureChart(element) {
    const custom = {
      chart: {
        height: 400
      },
      series: this.temperatureDataValue
    }

    let options = deepMerge(commonOptions(), custom)
    return Highcharts.chart(element, options)
  }

  applyComparisonOffset(value) {
    if (Object.keys(this.comparisonDataValue).length === 0) return

    this.charts.forEach(chart => {
      if (!isObject(chart)) return

      chart.series.forEach(s => {
        if (!this.comparisonDataValue[s.name]) return

        this.comparisonDataValue[s.name].forEach((d, index) => {
          const point = s.data[index]
          if (!point) return

          point.update([d[0] + value, d[1]], false, false)
        })
      })
      chart.redraw(false)
    })
  }

  onCompareInput() {
    if (!this.hasCompareRangeTarget) return

    const value = parseInt(this.compareRangeTarget.value)
    this.applyComparisonOffset(value)
  }

  onCompareReset(event) {
    event.preventDefault()
    if (!this.hasCompareRangeTarget) return

    this.compareRangeTarget.value = 0
    this.applyComparisonOffset(0)
  }

  handleColorSchemeChange() {
    if (document.body.classList.contains("system")) {
      this.initializeCharts()
    }
  }
}
