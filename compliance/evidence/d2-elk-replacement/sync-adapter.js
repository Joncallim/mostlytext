  const algorithms = [
    "layered", "stress", "mrtree", "radial", "force", "disco",
    "sporeOverlap", "sporeCompaction", "rectpacking",
  ];
  const worker = new module.exports.Worker();
  let response;
  let nextID = 0;
  worker.onmessage = (event) => {
    response = event.data;
  };

  function dispatch(command) {
    const id = nextID++;
    response = undefined;
    worker.dispatcher.saveDispatch({data: {...command, id}});
    if (!response || response.id !== id) {
      throw new Error("ELK worker did not reply synchronously");
    }
    if (Object.prototype.hasOwnProperty.call(response, "error")) {
      throw response.error;
    }
    return response.data;
  }

  dispatch({cmd: "register", algorithms});
  root.elkLayoutSync = function (graph) {
    try {
      const result = dispatch({cmd: "layout", graph, layoutOptions: {}, options: {}});
      if (result !== graph) {
        throw new Error("ELK worker did not return the original graph");
      }
    } catch (error) {
      if (root.console && typeof root.console.error === "function") {
        root.console.error("ELK layout error:", error);
      }
    }
    return graph;
  };
})(globalThis);
