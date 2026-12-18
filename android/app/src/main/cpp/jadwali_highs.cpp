#include "interfaces/highs_c_api.h"

#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <unordered_map>
#include <vector>

#ifdef _WIN32
#define JADWALI_EXPORT extern "C" __declspec(dllexport)
#else
#define JADWALI_EXPORT extern "C" __attribute__((visibility("default")))
#endif

namespace {
using CancelFlag = std::atomic<bool>;
std::mutex session_mutex;
std::mutex solver_mutex;
std::unordered_map<uint64_t, std::shared_ptr<CancelFlag>> sessions;
uint64_t next_session = 1;
static_assert(sizeof(HighsInt) == sizeof(int32_t), "Dart ABI requires 32-bit indices");

void interrupt(int, const char*, const HighsCallbackDataOut*,
               HighsCallbackDataIn* input, void* context) {
  if (input && static_cast<CancelFlag*>(context)->load(std::memory_order_relaxed))
    input->user_interrupt = 1;
}

struct Model {
  int32_t columns, rows, nonzeros, warm_count;
  const int32_t* start;
  const int32_t* index;
  const double* value;
  const double* cost;
  const double* lower;
  const double* upper;
  const double* row_lower;
  const double* row_upper;
  const int32_t* warm_index;
  double* solution;
};

enum Result : int32_t { Error = -1, Limit, Feasible, Optimal, Infeasible, Cancelled };
}  // namespace

JADWALI_EXPORT int32_t jadwali_highs_version() {
  return Highs_versionMajor() * 10000 + Highs_versionMinor() * 100 +
         Highs_versionPatch();
}

JADWALI_EXPORT void jadwali_highs_free(void* memory) { std::free(memory); }

JADWALI_EXPORT uint64_t jadwali_highs_session() {
  try {
    std::lock_guard<std::mutex> guard(session_mutex);
    if (sessions.size() >= 32) return 0;
    const auto id = next_session++;
    sessions.emplace(id, std::make_shared<CancelFlag>(false));
    return id;
  } catch (...) {
    return 0;
  }
}

JADWALI_EXPORT void jadwali_highs_close(uint64_t session) {
  std::lock_guard<std::mutex> guard(session_mutex);
  auto it = sessions.find(session);
  if (it == sessions.end()) return;
  it->second->store(true, std::memory_order_relaxed);
  sessions.erase(it);
}

JADWALI_EXPORT int32_t jadwali_highs_solve(const Model* model, uint64_t session,
                                        int32_t millis, int32_t nodes,
                                        int32_t first_feasible) {
  using Clock = std::chrono::steady_clock;
  const auto start = Clock::now();
  try {
    if (!model || model->columns <= 0 || model->columns > 30000 ||
        model->rows <= 0 || model->rows > 30000 ||
        model->nonzeros <= 0 || model->nonzeros > 350000 ||
        model->warm_count < 0 || model->warm_count > model->columns ||
        millis <= 0 || millis > 20000 || nodes <= 0)
      return Error;
    std::shared_ptr<CancelFlag> flag;
    {
      std::lock_guard<std::mutex> guard(session_mutex);
      const auto found = sessions.find(session);
      if (found == sessions.end()) return Cancelled;
      flag = found->second;
    }
    // Avoid concurrent branch-and-bound memory peaks. The Dart strategy is
    // immediately available if another worker is already using HiGHS.
    std::unique_lock<std::mutex> seat(solver_mutex, std::try_to_lock);
    if (!seat.owns_lock()) return Limit;
    std::unique_ptr<void, decltype(&Highs_destroy)> highs(Highs_create(), Highs_destroy);
    if (!highs) return Error;
    void* solver = highs.get();
    if (Highs_setBoolOptionValue(solver, "output_flag", 0) ||
        Highs_setIntOptionValue(solver, "threads", 1) ||
        Highs_setIntOptionValue(solver, "mip_max_nodes", nodes) ||
        Highs_setIntOptionValue(solver, "mip_pool_soft_limit", 1500) ||
        Highs_setCallback(solver, interrupt, flag.get()) ||
        Highs_startCallback(solver, kHighsCallbackMipInterrupt) ||
        Highs_startCallback(solver, kHighsCallbackSimplexInterrupt) ||
        Highs_startCallback(solver, kHighsCallbackIpmInterrupt))
      return Error;
    if (first_feasible &&
        Highs_setIntOptionValue(solver, "mip_max_improving_sols", 1))
      return Error;
    const std::vector<HighsInt> integer(model->columns, kHighsVarTypeInteger);
    if (Highs_passMip(solver, model->columns, model->rows, model->nonzeros,
                      kHighsMatrixFormatRowwise, kHighsObjSenseMinimize, 0.0,
                      model->cost, model->lower, model->upper, model->row_lower,
                      model->row_upper, model->start, model->index,
                      model->value, integer.data()) == kHighsStatusError)
      return Error;
    if (flag->load(std::memory_order_relaxed)) return Cancelled;
    auto elapsed = [&] {
      return std::chrono::duration<double>(Clock::now() - start).count();
    };
    double remaining = millis / 1000.0 - elapsed();
    if (remaining <= 0) return Limit;
    if (Highs_setDoubleOptionValue(solver, "time_limit", remaining)) return Error;
    if (model->warm_count) {
      const std::vector<double> warm(model->warm_count, 1.0);
      // A partial hint may fail; it must never constrain the search.
      Highs_setSparseSolution(solver, model->warm_count, model->warm_index, warm.data());
      remaining = millis / 1000.0 - elapsed();
      if (remaining <= 0) return Limit;
      if (Highs_setDoubleOptionValue(solver, "time_limit", remaining)) return Error;
    }
    const auto status = Highs_run(solver);
    const auto model_status = Highs_getModelStatus(solver);
    if (flag->load(std::memory_order_relaxed)) return Cancelled;
    if (status == kHighsStatusError) return Error;
    if (model_status == kHighsModelStatusInfeasible) return Infeasible;
    HighsInt primal = kHighsSolutionStatusNone;
    if (Highs_getIntInfoValue(solver, "primal_solution_status", &primal) ||
        primal != kHighsSolutionStatusFeasible)
      return Limit;
    if (Highs_getSolution(solver, model->solution, nullptr, nullptr, nullptr) ==
        kHighsStatusError)
      return Error;
    return model_status == kHighsModelStatusOptimal ? Optimal : Feasible;
  } catch (...) {
    return Error;
  }
}
