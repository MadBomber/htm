# frozen_string_literal: true

module Atlas
  class Observatory
    # Puts articles on a plane by what they say: those with close embeddings end
    # up close. It starts from the two directions in which the embeddings differ
    # most (PCA) and then moves the points until each has its nearest ones in
    # meaning beside it (t-SNE). Nothing is random, so the same articles give the
    # same map.
    module Layout
      PERPLEXITY = 12   # about how many neighbours a point holds on to
      ROUNDS     = 600
      EARLY      = 120  # rounds in which attraction is exaggerated, to gather the groups
      NEAR       = 8    # neighbours that .faithful looks at

      # spots: { id => [x, y] }, between 0 and 1. cosines: rows in the order of ids.
      Field = Data.define(:ids, :spots, :cosines, :faithful) do
        def place(id) = ids.bsearch_index { id <=> it }

        # @return [Float] cosine of two articles
        def cosine(one, other) = cosines[place(one)][place(other)]

        # @return [Integer, nil] the article closest in meaning
        def nearest(id, among:) = among.reject { it == id || !spots.key?(it) }.max_by { [cosine(id, it), -it] }

        # @return [Float] mean cosine of an article of one and another article of the other
        def mean(ones, others)
          pairs = ones.product(others).reject { |a, b| a == b }
          pairs.sum { |a, b| cosine(a, b) } / pairs.size
        end
      end

      module_function

      # @param ids [Array<Integer>]
      # @return [Hash{Integer => Array<Float>}] embedding of each that has one
      def vectors(db, ids)
        db[:nodes].where(id: ids).exclude(embedding: nil).select(:id, Sequel.cast(:embedding, :text).as(:embedding))
                  .to_h { [it[:id], parse(it[:embedding])] }
      end

      # @param text [String] a sparsevec: "{1:0.5,3:-0.25}/4", counted from 1
      # @return [Array<Float>]
      def parse(text)
        body, size = text.delete_prefix('{').split('}/')
        vector = Array.new(size.to_i, 0.0)
        body.split(',').each { |pair| pair.split(':').then { |at, value| vector[at.to_i - 1] = value.to_f } }
        vector.first(vector.rindex { !it.zero? }.to_i + 1)
      end

      # @param vectors [Hash{Integer => Array<Float>}]
      # @return [Field]
      def field(vectors)
        ids     = vectors.keys.sort
        cosines = cosines(vectors.values_at(*ids))
        points  = spread(refine(cosines, start(cosines)))
        Field.new(ids:, spots: ids.zip(points).to_h, cosines:, faithful: faithful(cosines, points))
      end

      def cosines(vectors)
        width = vectors.map(&:size).max.to_i
        units = vectors.map do |vector|
          length = Math.sqrt(vector.sum { it * it })
          (vector + Array.new(width - vector.size, 0.0)).map { length.zero? ? 0.0 : it / length }
        end
        rows = Array.new(units.size) { Array.new(units.size, 1.0) }
        units.each_index { |i| (0...i).each { |j| rows[i][j] = rows[j][i] = dot(units[i], units[j]) } }
        rows
      end

      def dot(one, other)
        sum = 0.0
        at  = 0
        while at < one.size
          sum += one[at] * other[at]
          at  += 1
        end
        sum
      end

      # The two main directions, from the products of the centred vectors: with
      # fewer articles than dimensions this is the smaller problem
      #
      # @return [Array<Array<Float>>] x and y of each
      def start(cosines)
        return [] if cosines.empty?

        centred = centre(cosines)
        first,  one = power(centred)
        second, two = power(centred, without: first)
        first.zip(second).map { |x, y| [x * Math.sqrt([one, 0.0].max), y * Math.sqrt([two, 0.0].max)] }
      end

      # @return [Array<Array<Float>>] products of the vectors once their mean is taken off
      def centre(products)
        size  = products.size
        means = products.map { it.sum / size }
        whole = means.sum / size
        products.each_with_index.map { |row, i| row.each_with_index.map { |value, j| value - means[i] - means[j] + whole } }
      end

      # Power iteration: multiplying again and again leaves the main direction
      #
      # @param without [Array<Float>, nil] a direction to stay square to
      # @return [Array(Array<Float>, Float)] the unit vector and its eigenvalue
      def power(matrix, without: nil, rounds: 200)
        vector = matrix.each_index.map { Math.sin((it * 12.9898) + 1) }
        value  = 0.0
        rounds.times do
          vector = matrix.map { dot(it, vector) }
          along  = without ? dot(vector, without) : 0.0
          vector = vector.zip(without).map { |own, other| own - (along * other) } if without
          value  = Math.sqrt(dot(vector, vector))
          return [vector.map { 0.0 }, 0.0] if value < 1e-12

          vector = vector.map { it / value }
        end
        [vector, value]
      end

      # t-SNE. Far fewer than a thousand points, so every pair is looked at.
      #
      # @param cosines [Array<Array<Float>>]
      # @param points [Array<Array<Float>>] where to start
      # @return [Array<Array<Float>>]
      def refine(cosines, points, rounds: ROUNDS)
        size = points.size
        return points if size < 5

        pull    = attraction(cosines)
        scale   = 1e-2 / (points.map { it[0].abs }.max.nonzero? || 1.0)
        xs, ys  = points.transpose.map { |axis| axis.map { it * scale } }
        dxs     = Array.new(size, 0.0)
        dys     = Array.new(size, 0.0)
        rounds.times do |round|
          fxs, fys = forces(pull, xs, ys, round < EARLY ? 6.0 : 1.0)
          keep     = round < EARLY ? 0.5 : 0.8
          size.times do |i|
            dxs[i] = (dxs[i] * keep) - (size * 0.35 * fxs[i])
            dys[i] = (dys[i] * keep) - (size * 0.35 * fys[i])
            xs[i] += dxs[i]
            ys[i] += dys[i]
          end
        end
        xs.zip(ys)
      end

      # How much each pair belongs together: the same total for every point,
      # shared out over about PERPLEXITY neighbours
      def attraction(cosines)
        size = cosines.size
        rows = cosines.each_with_index.map { |row, i| shares(row.map { 2 * (1 - it) }, i, Math.log([PERPLEXITY, (size - 1) / 3.0].min)) }
        Array.new(size) { |i| Array.new(size) { |j| [(rows[i][j] + rows[j][i]) / (2 * size), 1e-12].max } }
      end

      # @param distances [Array<Float>] from point +own+, squared
      # @param target [Float] entropy the shares must have
      def shares(distances, own, target)
        low, high, sharpness = 0.0, nil, 1.0
        nearest = distances.each_with_index.reject { |_d, j| j == own }.map(&:first).min
        result  = []
        60.times do
          weights = distances.each_with_index.map { |distance, j| j == own ? 0.0 : Math.exp((nearest - distance) * sharpness) }
          total   = weights.sum
          result  = weights.map { it / total }
          entropy = -result.sum { it.positive? ? it * Math.log(it) : 0.0 }
          break if (entropy - target).abs < 1e-5

          entropy > target ? low = sharpness : high = sharpness
          sharpness = high ? (low + high) / 2 : sharpness * 2
        end
        result
      end

      def forces(pull, xs, ys, exaggeration)
        size    = xs.size
        close   = Array.new(size) { Array.new(size, 0.0) }
        total   = 0.0
        size.times do |i|
          x, y, row = xs[i], ys[i], close[i]
          j = 0
          while j < i
            dx, dy = x - xs[j], y - ys[j]
            total += row[j] = 1.0 / (1.0 + (dx * dx) + (dy * dy))
            j += 1
          end
        end
        total *= 2
        fxs = Array.new(size, 0.0)
        fys = Array.new(size, 0.0)
        size.times do |i|
          x, y, row, ties = xs[i], ys[i], close[i], pull[i]
          j = 0
          while j < i
            near  = row[j]
            force = 4 * ((exaggeration * ties[j]) - (near / total)) * near
            dx, dy = force * (x - xs[j]), force * (y - ys[j])
            fxs[i] += dx
            fys[i] += dy
            fxs[j] -= dx
            fys[j] -= dy
            j += 1
          end
        end
        [fxs, fys]
      end

      # @return [Array<Array<Float>>] the same picture between 0 and 1, the longer side across
      def spread(points)
        return points.map { [0.5, 0.5] } if points.size < 2

        axes = points.transpose
        axes = axes.reverse if (axes[1].max - axes[1].min) > (axes[0].max - axes[0].min)
        axes.map { |axis| axis.minmax.then { |low, high| axis.map { high > low ? ((it - low) / (high - low)).round(4) : 0.5 } } }.transpose
      end

      # @return [Float] share of each article's closest NEAR in meaning that are
      #   also among its closest NEAR on the map
      def faithful(cosines, points, near: NEAR)
        size = points.size
        near = [near, size - 1].min
        return 1.0 if near < 1

        kept = size.times.sum do |i|
          others  = (0...size).reject { it == i }
          meaning = others.max_by(near) { cosines[i][it] }
          plane   = others.min_by(near) { ((points[i][0] - points[it][0])**2) + ((points[i][1] - points[it][1])**2) }
          (meaning & plane).size
        end
        kept.fdiv(size * near)
      end

      # Puts alike items side by side: joins the two most alike chains at their
      # most alike ends until one is left
      #
      # @yieldparam pair [Object] two items; the block says how alike they are
      # @return [Array]
      def seriate(items)
        chains = items.map { [it] }
        while chains.size > 1
          one, other = chains.combination(2).max_by { |a, b| a.product(b).sum { |x, y| yield(x, y) }.fdiv(a.size * b.size) }
          ways = [[one, other], [one, other.reverse], [one.reverse, other], [one.reverse, other.reverse]]
          best = ways.max_by { |a, b| yield(a.last, b.first) }.flatten(1)
          chains = chains.reject { it.equal?(one) || it.equal?(other) } << best
        end
        chains.first.to_a
      end
    end
  end
end
